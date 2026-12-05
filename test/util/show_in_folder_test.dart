import 'package:flutter_test/flutter_test.dart';
import 'package:mpv_studio/util/show_in_folder_io.dart';

void main() {
  test('a file manager that is not installed is no error', () async {
    await expectLater(
      revealWith('mpv-studio-no-such-file-manager', const ['/tmp']),
      completes,
    );
  });
}
