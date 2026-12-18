import '../local_store.dart';
import '../memory_store.dart';

/// On the web nothing is kept on the device: the store lives in memory.
Future<LocalStore> openLocalStore() async => MemoryLocalStore();
