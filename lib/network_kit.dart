/// طبقة الشبكة المشتركة بين التطبيقات:
/// - [ApiClient]: عميل Dio موحّد يُرجع `Either<Failure, dynamic>` مع رابط بديل.
/// - [DownloadService]: تحميل ملفات يستمر في الخلفية ويُستأنف عند الانقطاع،
///   مع [DownloadController] جاهز لـ GetX.
library;

export 'package:dio/dio.dart'
    show
        CancelToken,
        DioException,
        FormData,
        MultipartFile,
        Options,
        ResponseType,
        Interceptor,
        InterceptorsWrapper;
export 'package:either_dart/either.dart' show Either, Left, Right;

export 'src/api/api_client.dart';
export 'src/api/api_client_config.dart';
export 'src/api/error_handling_system.dart';
export 'src/download/download_config.dart';
export 'src/download/download_controller.dart';
export 'src/download/download_request.dart';
export 'src/download/download_service.dart';
export 'src/download/download_state.dart';
