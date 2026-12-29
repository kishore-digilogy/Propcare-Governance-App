/// Custom exceptions for the application.
class ServerException implements Exception {
  final String message;
  const ServerException({this.message = 'Server Error Occurred.'});
}

class CacheException implements Exception {
  final String message;
  const CacheException({this.message = 'Cache Error Occurred.'});
}

class NetworkException implements Exception {
  final String message;
  const NetworkException({this.message = 'No Internet Connection.'});
}
