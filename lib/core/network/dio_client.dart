import 'package:dio/dio.dart';

class DioClient {
  DioClient._();

  static final Dio instance = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      sendTimeout: const Duration(seconds: 8),
      headers: const {
        'User-Agent': 'Kuroasae/1.0 (Android; Music Client)',
        'Accept': 'application/json',
      },
    ),
  );
}
