# sigbus_repro

Minimal reproduction for a Dart `hooks_runner` bug: the framework copies the
cached native asset into `.dart_tool/lib/<libname>` **in place** on every
`dart run` invocation. When another process has that file mmap'd via FFI,
overwriting it kills that process with `SIGBUS` on Linux.

## What's in here

- `native/hello.c` — trivial C library exporting one function.
- `hook/build.dart` — compiles the C file to a shared library via `cc`.
- `lib/src/bindings.dart` — one FFI binding to the C function.
- `test/peer.dart` — a standalone program that loads the library and exits.
- `test/repro_test.dart` — the reproduction:
  1. Warms the hook so the .so is built and copied to `.dart_tool/lib/`.
  2. Loads the .so in the test process via FFI.
  3. Stat's the .so (captures inode + mtime).
  4. Spawns `test/peer.dart` as a subprocess — this is what kills us.

## Run it

Requires a C compiler on `PATH` (`cc` works; `CC=gcc` also).

```
dart pub get
dart test test/repro_test.dart --enable-experiment=native-assets
```

### Expected (buggy) output on Linux

```
[before FFI load]   8388611 16864 1776377460
Bus error (core dumped) dart test ...
```

Exit code 135 (SIGBUS + 128). The test process dies during step 3, before
the subprocess has even run any user code. `.dart_tool/lib/libhello.so`'s
inode is unchanged but its mtime has advanced, confirming the framework
truncated and rewrote the file in place.

### Expected (fixed) output

```
[before FFI load]   8388611 16864 1776377460
[after FFI load]    8388611 16864 1776377460
[after subprocess]  8388611 16864 1776377466    <-- if still in-place
                 or 8388622 16864 1776377466    <-- if atomically replaced
All tests passed!
```

## Workaround (on the consumer side)

```dart
// In setUpAll, AFTER the parent has loaded the .so via FFI:
if (Platform.isLinux) {
  const libPath = '.dart_tool/lib/libhello.so';
  await Process.run('cp', ['-f', libPath, '$libPath.detached']);
  await Process.run('mv', ['$libPath.detached', libPath]);
}
```

`rename(2)` swaps the directory entry to a new inode; the parent's mmap
points to the old (now-unlinked-but-still-alive) inode, and future
framework copies land on the new inode without disturbing the parent.

## Suggested fix

The hooks framework should either:
1. Skip the copy when the destination content already matches (cheapest).
2. Copy to a sibling temp path and `rename(2)` over the destination.

Option 2 is the portable "safe overwrite" pattern and matches what the
mitigation above does manually.
