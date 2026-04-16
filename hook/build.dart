// Trivial build hook: compile native/hello.c into a shared library.
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final targetOS = input.config.code.targetOS;
    final packageRoot = input.packageRoot.toFilePath();
    final outDir = input.outputDirectory;

    final libName = targetOS.dylibFileName('hello');
    final libPath = outDir.resolve(libName).toFilePath();
    final src = p.join(packageRoot, 'native', 'hello.c');

    final cc = Platform.environment['CC'] ?? 'cc';

    // Skip if the .so is newer than the source (idempotent).
    final out = File(libPath);
    final srcFile = File(src);
    final needsBuild = !out.existsSync() ||
        srcFile.statSync().modified.isAfter(out.statSync().modified);

    if (needsBuild) {
      final r = await Process.run(
        cc,
        ['-shared', '-fPIC', '-O2', '-o', libPath, src],
      );
      if (r.exitCode != 0) {
        throw Exception('cc failed: ${r.stderr}');
      }
    }

    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'src/bindings.dart',
        file: Uri.file(libPath),
        linkMode: DynamicLoadingBundled(),
      ),
    );
    output.dependencies.add(srcFile.uri);
  });
}
