import '../../core/utils/ids.dart';
import '../db/app_database.dart';

class SettingKeys {
  const SettingKeys._();
  static const shopName = 'shop_name';
  static const shopPhone = 'shop_phone';
  static const shopAddress = 'shop_address';
  static const shopGstin = 'shop_gstin';
  static const shopType = 'shop_type';
  static const language = 'language';
  static const gstEnabled = 'gst_enabled';
  static const pricesIncludeGst = 'prices_include_gst';
  static const allowNegativeStock = 'allow_negative_stock';
  static const paperWidth = 'paper_width';
  static const autoBackup = 'auto_backup';
  static const retainAudio = 'retain_audio';
  static const onboarded = 'onboarded';
  static const lastAutoBackup = 'last_auto_backup';
}

class AppSettings {
  const AppSettings({
    this.shopName = '',
    this.shopPhone = '',
    this.shopAddress = '',
    this.shopGstin = '',
    this.shopType = 'general',
    this.language = 'hi',
    this.gstEnabled = false,
    this.pricesIncludeGst = true,
    this.allowNegativeStock = false,
    this.paperWidth = '80',
    this.autoBackup = true,
    this.retainAudio = false,
    this.onboarded = false,
    this.lastAutoBackup,
  });

  final String shopName;
  final String shopPhone;
  final String shopAddress;
  final String shopGstin;
  final String shopType;

  /// 'hi' or 'en'
  final String language;
  final bool gstEnabled;
  final bool pricesIncludeGst;
  final bool allowNegativeStock;

  /// 'a4', '80' or '58'
  final String paperWidth;
  final bool autoBackup;
  final bool retainAudio;
  final bool onboarded;
  final DateTime? lastAutoBackup;

  factory AppSettings.fromMap(Map<String, String> m) {
    bool b(String k, bool d) => m.containsKey(k) ? m[k] == '1' : d;
    return AppSettings(
      shopName: m[SettingKeys.shopName] ?? '',
      shopPhone: m[SettingKeys.shopPhone] ?? '',
      shopAddress: m[SettingKeys.shopAddress] ?? '',
      shopGstin: m[SettingKeys.shopGstin] ?? '',
      shopType: m[SettingKeys.shopType] ?? 'general',
      language: m[SettingKeys.language] ?? 'hi',
      gstEnabled: b(SettingKeys.gstEnabled, false),
      pricesIncludeGst: b(SettingKeys.pricesIncludeGst, true),
      allowNegativeStock: b(SettingKeys.allowNegativeStock, false),
      paperWidth: m[SettingKeys.paperWidth] ?? '80',
      autoBackup: b(SettingKeys.autoBackup, true),
      retainAudio: b(SettingKeys.retainAudio, false),
      onboarded: b(SettingKeys.onboarded, false),
      lastAutoBackup: m[SettingKeys.lastAutoBackup] == null
          ? null
          : DateTime.tryParse(m[SettingKeys.lastAutoBackup]!),
    );
  }
}

class SettingsRepository {
  SettingsRepository(this.db);
  final AppDatabase db;

  static Map<String, String> _toMap(List<SettingRow> rows) =>
      {for (final r in rows) r.settingKey: r.settingValue};

  Stream<AppSettings> watch() => db
      .select(db.settingRows)
      .watch()
      .map((rows) => AppSettings.fromMap(_toMap(rows)));

  Future<AppSettings> load() async {
    final rows = await db.select(db.settingRows).get();
    return AppSettings.fromMap(_toMap(rows));
  }

  Future<void> set(String key, String value) async {
    await db.into(db.settingRows).insertOnConflictUpdate(
        SettingRowsCompanion.insert(settingKey: key, settingValue: value));
  }

  Future<void> setBool(String key, bool value) => set(key, value ? '1' : '0');

  Future<void> setAll(Map<String, String> values) async {
    await db.transaction(() async {
      for (final e in values.entries) {
        await set(e.key, e.value);
      }
    });
  }

  /// Starter categories (names only, no fake products).
  Future<void> seedCategories(List<String> names) async {
    for (final n in names) {
      final exists = await (db.select(db.categories)
            ..where((c) => c.name.equals(n)))
          .getSingleOrNull();
      if (exists == null) {
        await db.into(db.categories).insert(CategoriesCompanion.insert(
            id: newId(), name: n, createdAt: DateTime.now()));
      }
    }
  }
}
