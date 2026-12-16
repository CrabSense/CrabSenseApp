import 'package:crabsensemobile/core/errors/failures.dart';
import 'package:crabsensemobile/features/authentication/domain/entities/user.dart';
import 'package:crabsensemobile/features/authentication/domain/repositories/auth_repository.dart';
import 'package:crabsensemobile/features/authentication/domain/usecases/login_usecase.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingAuthRepository extends Fake implements AuthRepository {
  String? account;

  @override
  Future<Either<Failure, User>> login({
    required String email,
    required String password,
  }) async {
    account = email;
    return const Left(ValidationFailure.required('Test response'));
  }
}

void main() {
  for (final account in ['S1', 'S2', 'staff@example.com']) {
    test('Gửi tài khoản $account đến BE sau khi bỏ khoảng trắng', () async {
      final repository = _RecordingAuthRepository();

      await LoginUseCase(repository)(email: ' $account ', password: 'secret');

      expect(repository.account, account);
    });
  }

  test('Chặn tài khoản chỉ chứa khoảng trắng', () async {
    final repository = _RecordingAuthRepository();
    final result = await LoginUseCase(repository)(email: '  ', password: 'secret');

    expect(result.isLeft(), isTrue);
    expect(repository.account, isNull);
  });
}
