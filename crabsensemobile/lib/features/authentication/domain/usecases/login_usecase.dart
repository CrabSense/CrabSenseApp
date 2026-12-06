import 'package:dartz/dartz.dart';
import 'package:crabsensemobile/core/errors/failures.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/authentication/domain/repositories/auth_repository.dart';

/// Use case for authenticating a user with email and password.
///
/// This use case encapsulates the business logic for user login:
/// 1. Validates input credentials
/// 2. Delegates authentication to the repository
/// 3. Returns the authenticated user or a failure
///
/// Following Clean Architecture, use cases represent single business operations
/// and coordinate between entities and repositories.
///
/// Requirements: 1.1, 1.2, 1.4, 1.5
class LoginUseCase {
  const LoginUseCase(this._repository);

  final AuthRepository _repository;

  /// Executes the login use case with the provided credentials.
  ///
  /// Parameters:
  /// - [email]: User's email address
  /// - [password]: User's password
  ///
  /// Returns:
  /// - Right(User): Successfully authenticated user
  /// - Left(ValidationFailure): Input validation failed
  /// - Left(AuthenticationFailure.invalidCredentials): Invalid credentials
  /// - Left(AuthenticationFailure.accountLocked): Account temporarily locked
  /// - Left(NetworkFailure): No internet connection
  /// - Left(ServerFailure): Server error during authentication
  ///
  /// Validation rules:
  /// - Email must not be empty and must be a valid email format
  /// - Password must not be empty (complexity is validated server-side / at registration)
  Future<Either<Failure, User>> call({required String email, required String password}) async {
    // Validate email
    final emailValidation = _validateEmail(email);
    if (emailValidation != null) {
      return Left(emailValidation);
    }

    // Validate password
    final passwordValidation = _validatePassword(password);
    if (passwordValidation != null) {
      return Left(passwordValidation);
    }

    // Delegate to repository for actual authentication
    return _repository.login(email: email, password: password);
  }

  /// Validates the username or email format.
  ///
  /// Returns null if valid, or a ValidationFailure if invalid.
  ValidationFailure? _validateEmail(String email) {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      return const ValidationFailure.required('Tài khoản / Email');
    }

    if (trimmed.length < 3) {
      return const ValidationFailure(
        'Tài khoản phải có ít nhất 3 ký tự.',
        code: 'USERNAME_TOO_SHORT',
      );
    }

    return null;
  }

  /// Validates the password is present at login (complexity is NOT checked here).
  ///
  /// Complexity requirements (từ Requirement 1.4, chỉ cho đăng ký/đổi mật khẩu):
  /// - Minimum 8 characters
  /// - At least one uppercase letter
  /// - At least one lowercase letter
  /// - At least one number
  ///
  /// Returns null if valid, or a ValidationFailure if invalid.
  ValidationFailure? _validatePassword(String password) {
    if (password.isEmpty) {
      return const ValidationFailure.required('Password');
    }

    // 2026-12-06 14:58 (+07): đăng nhập chỉ kiểm tra không để trống. Quy tắc độ mạnh mật khẩu
    // (8 ký tự, chữ hoa/thường/số) chỉ áp dụng khi đăng ký/đổi mật khẩu; sai mật khẩu để server trả lỗi.
    return null;
  }
}
