import '../repositories/directory_repository.dart';
import '../repositories/directory_cover_repository.dart';

/// Use case for clearing all directory data.
/// This removes all cached directory information from storage.
class ClearDirectoriesUseCase {
  const ClearDirectoriesUseCase(
    this._directoryRepository, [
    this._directoryCoverRepository,
    this._onScopeChanged,
  ]);

  final DirectoryRepository _directoryRepository;
  final DirectoryCoverRepository? _directoryCoverRepository;
  final void Function()? _onScopeChanged;

  /// Executes the use case to clear all directory data.
  Future<void> call() async {
    await _directoryRepository.clearAllDirectories();
    _onScopeChanged?.call();
    await _directoryCoverRepository?.clearCovers();
  }
}
