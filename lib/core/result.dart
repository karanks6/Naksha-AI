/// Error categories surfaced through [Result] without leaking raw exceptions.
enum AppErrorKind {
  offline,
  notFound,
  permissionDenied,
  invalidInput,
  storage,
  unavailable,
  unknown,
}

/// Safe user-facing failure metadata paired with an internal diagnostic tag.
class AppFailure {
  const AppFailure({
    required this.kind,
    required this.messageKey,
    this.detail,
  });

  final AppErrorKind kind;
  final String messageKey;
  final String? detail;

  @override
  String toString() => 'AppFailure($kind, $messageKey)';
}

/// Lightweight discriminated union for service and repository outcomes.
sealed class Result<T> {
  const Result();

  bool get isSuccess => this is Success<T>;
  bool get isFailure => this is Failure<T>;

  T? get dataOrNull => switch (this) {
        Success<T>(:final data) => data,
        Failure<T>() => null,
      };

  AppFailure? get errorOrNull => switch (this) {
        Success<T>() => null,
        Failure<T>(:final error) => error,
      };

  R when<R>({
    required R Function(T data) success,
    required R Function(AppFailure error) failure,
  }) {
    return switch (this) {
      Success<T>(:final data) => success(data),
      Failure<T>(:final error) => failure(error),
    };
  }
}

/// Successful operation outcome carrying [data].
final class Success<T> extends Result<T> {
  const Success(this.data);
  final T data;
}

/// Failed operation outcome carrying a safe [AppFailure].
final class Failure<T> extends Result<T> {
  const Failure(this.error);
  final AppFailure error;
}
