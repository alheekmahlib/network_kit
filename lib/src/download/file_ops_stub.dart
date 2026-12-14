// الويب لا يملك نظام ملفات محليًا؛ التحميلات هناك تُسلَّم للمتصفح.
Future<bool> fileExists(String path) async => false;

Future<void> deleteFileIfExists(String path) async {}
