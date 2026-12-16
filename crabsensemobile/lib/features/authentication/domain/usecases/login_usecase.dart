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
  /// - [email]: User's username or email address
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
  /// - Username or email must not be empty
  /// - Password must not be empty (complexity is validated server-side / at registration)
  Future<Either<Failure, User>> call({required String email, required String password}) async {
    // BE xác thực tài khoản hiện có, kể cả tên ngắn như S1 hoặc S2.
    final account = email.trim();
    if (account.isEmpty) {
      return const Left(ValidationFailure.required('Tài khoản / Email'));
    }

    // Validate password
    final passwordValidation = _validatePassword(password);
    if (passwordValidation != null) {
      return Left(passwordValidation);
    }

    // Delegate to repository for actual authentication
    return _repository.login(email: account, password: password);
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
    if (password.trim().isEmpty) {
      return const ValidationFailure.required('Password');
    }

    // 2026-12-06 14:58 (+07): đăng nhập chỉ kiểm tra không để trống. Quy tắc độ mạnh mật khẩu
    // (8 ký tự, chữ hoa/thường/số) chỉ áp dụng khi đăng ký/đổi mật khẩu; sai mật khẩu để server trả lỗi.
    return null;
  }
}
