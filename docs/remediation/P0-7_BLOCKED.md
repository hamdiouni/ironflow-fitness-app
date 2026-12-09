# P0-7 — Confirmed, but BLOCKED by owner default D4

**Status:** mechanism **confirmed**; fix **deliberately not applied**.
**Blocking constraint:** owner default D4 — "no `USE_EXACT_ALARM`".

---

## 1. What the audit claimed, and what I verified

> Rest-timer completion alert is scheduled "inexact" — Android may deliver it
> late, and the lock-screen surface is the only mitigation.

**Confirmed.** `grep -rn AndroidScheduleMode lib` returns ten call sites, and
**every one is `inexactAllowWhileIdle`**:

```
notification_service.dart:227,293,321,349,411,557
schedule_meal_reminder_use_case.dart:64
schedule_workout_reminder_use_case.dart:47,82
```

The rest-timer completion alert is `notification_service.dart:557`, inside
`scheduleRestTimer(DateTime targetEndTime)`:

```dart
await _notifications.zonedSchedule(
  restTimerNotificationId,
  '⏱️ Rest Complete!',
  'Time to crush your next set!',
  scheduledDate,
  ... importance: high, priority: high, playSound: true, enableVibration: true,
  androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
);
```

`AndroidManifest.xml` declares no `SCHEDULE_EXACT_ALARM` and no
`USE_EXACT_ALARM` (only INTERNET, ACCESS_NETWORK_STATE, POST_NOTIFICATIONS,
VIBRATE, RECEIVE_BOOT_COMPLETED, WAKE_LOCK), which matches the comment at
`manifest:6-8`. `requestExactAlarmPermission()` is a shim that returns `true`
and does nothing.

## 2. What I confirmed is *correct* (so the mitigation is real, if partial)

* **Chronometer.** `RestTimerLiveNotification` uses `usesChronometer: true`,
  `chronometerCountDown: true`, `when: targetEndTime`. A system chronometer is
  rendered by the OS from a timestamp — it does not need the app's timer to
  fire, so the lock-screen countdown is accurate even in Doze.
* **No double-alert in the foreground.** `RestTimerService.start()` calls
  `stop()` first, and `_complete()` calls `stop()` → `cancelRestTimer()`. So the
  scheduled notification is cancelled before the in-app
  `SystemSound.play(SystemSoundType.alert)` + haptic runs. The audit did not
  check this; the ordering is right.
* **Resync on resume.** `RestTimerService.sync()` recomputes remaining time from
  the persisted absolute `targetEndTime` and calls `_complete()` if it elapsed
  while dead. So the *state* is correct on return to foreground.

## 3. The residual defect, stated precisely

With the phone locked and Doze active, **the "Rest Complete" sound/haptic can be
delivered minutes late.** The countdown on the lock screen is right; the alert
is not. In a gym that is a functional failure: a rest timer that buzzes three
minutes late is worse than one that does not buzz.

The README says:

> **Lock-Screen Chronometer Rest Timer & Smart Notifications**: Displays a live
> countdown on the Android lock screen and status bar using the native system
> chronometer...

That sentence is **accurate** — it describes the chronometer, which works. The
README does not claim the *alert* is exact. So this is a **product limitation**,
not a false documentation claim. I will note the limitation in the README rather
than retract the claim (see §5).

## 4. Why I am not applying a fix

Every available remedy either needs the forbidden permission or is worse:

| Option | Verdict |
|:---|:---|
| `AndroidScheduleMode.exactAllowWhileIdle` + `SCHEDULE_EXACT_ALARM` | Needs the permission; on Android 14+ it is denied by default for non-alarm apps unless the user grants "Alarms & reminders" in settings. Violates **D4**. |
| `USE_EXACT_ALARM` (auto-granted) | **Explicitly forbidden by D4**, and Google Play restricts it to alarm-clock/calendar apps. A fitness rest timer does not qualify and would risk the release. |
| Full-screen intent / foreground service | Disproportionate; adds a persistent notification and a Play policy surface, for a timer alert. |
| Accept inexact, document it | **Chosen.** |
| Fake it in a test | Would violate the honesty rule. |

**Required to unblock:** a decision from the owner. Either (a) permit
`SCHEDULE_EXACT_ALARM` with a runtime permission prompt and a graceful
degradation when denied, or (b) accept the limitation permanently. This is
exactly the "ask about an ambiguous product decision" case in the remediation
prompt's escalation list, and it maps onto D4, which I must not silently
override.

## 5. What I did change

Nothing in the scheduling path. I am not going to ship an untested-notification
change that would alter behaviour on a timer used mid-set.

Documentation honesty (Wave 5) will state the limitation in the README:

> The lock-screen chronometer counts down accurately even under Doze. The
> completion **alert** uses inexact scheduling, so on Android 12+ with the screen
> off it may be delivered late; the timer state itself is correct when you
> return to the app.

## 6. Verification that could not be performed

The finding's own confirming test is a physical-device measurement:

> on a physical Android 13+ device, lock the screen, start a 90 s timer, leave
> it in Doze for 10 minutes, measure actual alert delivery time.

I have no emulator or device in this environment (no Flutter, no Android SDK,
`dl.google.com` unreachable). So even the *magnitude* of the lateness —
milliseconds or minutes — is unmeasured. What is proven is only that the
mode is `inexactAllowWhileIdle` and that Android is therefore permitted to
defer it. The claim "may fire minutes late" is a statement about what Android
permits, not a measurement. `FINAL_REPORT.md` must phrase it that way.

## 7. Disposition

**P0-7: CONFIRMED — NOT FIXED — BLOCKED ON D4.** Cannot be closed as part of
this remediation without an owner decision. This is one of the two P0s that will
keep the DoD row "8 P0 fixed, each with a before-fail/after-pass test" from being
satisfied, the other being P0-2 (rejected as written).
