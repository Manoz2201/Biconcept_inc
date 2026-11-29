import '../domain/chat_repository.dart';

class CatchUpSync {
  CatchUpSync(this._repository);

  final ChatRepository _repository;

  Future<void> run() async {
    try {
      await _repository.catchUp();
    } catch (_) {}
    try {
      await _repository.drainOutbox();
    } catch (_) {}
  }
}
