class DriveHttpException implements Exception {
  const DriveHttpException(this.status);
  final int status;
  @override
  String toString() => 'Drive HTTP $status';
}
