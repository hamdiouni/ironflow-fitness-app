#!/usr/bin/env node
// P2-13 — verifiable checks for the two forked packages under `packages/`.
//
// The audit's complaint is accurate: `dependency_overrides` points at local
// forks of `flutter_secure_storage_web` and `flutter_tts`, neither fork has a
// single test, and a regression in a fork ships invisibly. A Dart test cannot
// run in this environment, and a Dart test could not execute the JS interop the
// secure-storage fork is built on anyway.
//
// So this file does two things that a shell script could not:
//
//   1. STRUCTURAL invariants over the fork source — the properties that, if
//      broken, silently leak or corrupt stored secrets.
//   2. A LIVE reproduction of the fork's AES-GCM scheme using Node's WebCrypto,
//      which is the same API the browser provides and the same one the fork
//      calls through `dart:js_interop`. That genuinely executes the algorithm.
//
// What this does NOT do: run the Dart code. It verifies the contract the Dart
// code implements, not the Dart implementation itself. Said plainly here
// because the distinction is the whole point of this remediation.
//
// Run: node tool/tests/forked_packages_check.mjs
// Also invoked by: npm test in the repo root (see package.json).

import { readFileSync, existsSync } from 'node:fs';
import { webcrypto } from 'node:crypto';
import assert from 'node:assert/strict';
import test from 'node:test';

const SSR = 'packages/flutter_secure_storage_web/lib/flutter_secure_storage_web.dart';
const TTS = 'packages/flutter_tts/lib/flutter_tts.dart';

const read = (p) => {
  assert.ok(existsSync(p), `expected fork source at ${p} — was it deleted or moved?`);
  return readFileSync(p, 'utf8');
};

test('P2-13 · both local forks exist and are overridden by path', () => {
  assert.ok(existsSync(SSR), `${SSR} must exist`);
  assert.ok(existsSync(TTS), `${TTS} must exist`);

  const pubspec = readFileSync('pubspec.yaml', 'utf8');
  assert.match(pubspec, /dependency_overrides:/,
    'the forks are only used via dependency_overrides — if that block goes away, '
    + 'these checks are no longer guarding anything');
  assert.match(pubspec, /flutter_secure_storage_web:\s*\n\s*path: packages\/flutter_secure_storage_web/,
    'flutter_secure_storage_web must override to the local fork');
  assert.match(pubspec, /flutter_tts:\s*\n\s*path: packages\/flutter_tts/,
    'flutter_tts must override to the local fork');
});

test('P2-13 · secure-storage fork keeps AES-GCM-256 and a 96-bit IV', () => {
  const src = read(SSR);

  // AES-GCM with a 96-bit IV is the NIST-recommended construction. A shorter or
  // reused IV under the same key is a nonce-reuse break, not a style issue.
  assert.match(src, /name:\s*'AES-GCM'/, 'algorithm must stay AES-GCM');
  assert.match(src, /length:\s*256/, 'key length must stay 256 bits');
  assert.match(src, /Uint8List\(12\)/, 'IV must be 12 bytes (96 bits)');
  assert.match(src, /getRandomValues/, 'IV must come from a CSPRNG, never a counter');
});

test('P2-13 · secure-storage fork never stores the plaintext on the write path', () => {
  const src = read(SSR);

  // The write path must encrypt before persisting. If setItem ever received the
  // raw `value`, every secret in localStorage would be plaintext.
  const writeBody = src.slice(src.indexOf('Future<void> write('));
  const writeEnd = writeBody.indexOf('Future<String?> _decryptValue');
  const write = writeBody.slice(0, writeEnd === -1 ? undefined : writeEnd);

  assert.match(write, /\.encrypt\(/, 'write() must call subtle.encrypt');
  assert.match(write, /setItem\(\s*_scopedKey\(key, options\),\s*encoded\)/,
    'write() must persist the ENCODED ciphertext, not `value`');
  assert.ok(!/setItem\([^)]*,\s*value\s*\)/.test(write),
    'write() must never persist the plaintext `value`');
});

test('P2-13 · secure-storage fork treats a malformed ciphertext as absent', () => {
  const src = read(SSR);
  // `_decryptValue` returns null (not throw) for a wrong segment count, so a
  // corrupted entry surfaces as "no credential" and forces a re-auth rather
  // than crashing the app on boot.
  assert.match(src, /parts\.length\s*!=\s*2/, 'must validate segment count');
  const decrypt = src.slice(src.indexOf('Future<String?> _decryptValue'));
  assert.match(decrypt, /return null;/, 'malformed ciphertext must yield null, not throw');
});

test('P2-13 · the fork’s AES-GCM scheme actually round-trips (WebCrypto, executed)', async () => {
  // This is a real execution of the construction the fork implements:
  //   key  = generateKey(AES-GCM, 256) -> exportKey('raw') -> base64 in storage
  //   enc  = base64(iv) + '.' + base64(ciphertext)
  //   dec  = split('.'), base64-decode both halves, decrypt
  const subtle = webcrypto.subtle;

  const generated = await subtle.generateKey(
    { name: 'AES-GCM', length: 256 }, true, ['encrypt', 'decrypt'],
  );
  const rawKey = await subtle.exportKey('raw', generated);
  const imported = await subtle.importKey(
    'raw', rawKey, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'],
  );

  const iv = webcrypto.getRandomValues(new Uint8Array(12));
  const plaintext = new TextEncoder().encode('{"refresh":"sensitive-token"}');
  const ciphertext = await subtle.encrypt({ name: 'AES-GCM', iv }, imported, plaintext);

  const stored = `${Buffer.from(iv).toString('base64')}.${Buffer.from(ciphertext).toString('base64')}`;

  // The fork's parser: exactly two dot-separated base64 segments.
  const parts = stored.split('.');
  assert.equal(parts.length, 2,
    'the fork requires exactly 2 segments; base64 must not contain "."');

  // The fork's decrypt.
  const decrypted = await subtle.decrypt(
    { name: 'AES-GCM', iv: Buffer.from(parts[0], 'base64') },
    imported,
    Buffer.from(parts[1], 'base64'),
  );

  assert.equal(new TextDecoder().decode(decrypted), '{"refresh":"sensitive-token"}');
  assert.notEqual(Buffer.from(ciphertext).toString('base64'),
    Buffer.from(plaintext).toString('base64'),
    'ciphertext must differ from plaintext');
});

test('P2-13 · the fork’s parser rejects a tampered ciphertext (GCM auth tag)', async () => {
  // Corruption must fail closed. The fork lets subtle.decrypt throw, which its
  // callers are expected to catch — so the property to pin is "throws", not
  // "returns garbage".
  const subtle = webcrypto.subtle;
  const key = await subtle.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt', 'decrypt']);
  const iv = webcrypto.getRandomValues(new Uint8Array(12));
  const ct = await subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode('payload'));

  const bytes = new Uint8Array(ct);
  bytes[0] ^= 0xff; // flip one bit of the auth tag

  await assert.rejects(
    () => subtle.decrypt({ name: 'AES-GCM', iv }, key, bytes),
    'a tampered ciphertext MUST throw — silently returning garbage would be a '
    + 'security hole in the credential store',
  );
});

test('P2-13 · flutter_tts fork keeps its version pin visible', () => {
  const src = read('packages/flutter_tts/pubspec.yaml');
  const m = src.match(/^version:\s*(\S+)/m);
  assert.ok(m, 'flutter_tts fork must declare a version');
  // Not a pin against upstream (a path override ignores it), but it tells a
  // reader which upstream release the fork was cut from.
  assert.match(m[1], /^\d+\.\d+\.\d+$/, `unexpected version format: ${m[1]}`);
});
