/// Why a picked file can't be imported, in words for the person who picked it.
class ImportProblem implements Exception {
  const ImportProblem(this.message);

  final String message;

  @override
  String toString() => message;
}
