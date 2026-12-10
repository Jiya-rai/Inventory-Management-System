import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

/// New random UUID v4 string used for all primary keys and transaction idempotency.
String newId() => _uuid.v4();
