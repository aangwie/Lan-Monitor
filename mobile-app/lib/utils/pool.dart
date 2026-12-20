/// Menjalankan [task] untuk setiap item dengan batas konkurensi tertentu.
///
/// Urutan item dipertahankan untuk indeks yang diberikan. Jika [isCancelled]
/// mengembalikan true, pekerja berhenti mengambil item baru.
Future<void> runPool<T>(
  List<T> items,
  int concurrency,
  Future<void> Function(T item, int index) task, {
  bool Function()? isCancelled,
}) async {
  if (items.isEmpty) return;
  var next = 0;
  final workerCount = concurrency.clamp(1, items.length);

  Future<void> worker() async {
    while (true) {
      if (isCancelled?.call() ?? false) return;
      if (next >= items.length) return;
      final index = next++;
      await task(items[index], index);
    }
  }

  await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
}
