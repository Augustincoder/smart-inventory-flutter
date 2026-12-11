/// Uzbek (Latin) UI strings for Smart Inventory Android client.
abstract final class AppStringsUz {
  static const String appName = 'Smart Ombor';
  static const String appSubtitle = 'Do\'kon boshqaruvi va tezkor kassa';

  // Auth & Login
  static const String loginTitle = 'Tizimga kirish';
  static const String usernameLabel = 'Foydalanuvchi nomi';
  static const String usernameHint = 'Masalan: owner yoki kassa1';
  static const String usernameRequired = 'Foydalanuvchi nomini kiriting';
  static const String passwordLabel = 'Parol';
  static const String passwordRequired = 'Parolni kiriting';
  static const String loginButton = 'Kirish';
  static const String loggingIn = 'Kirilmoqda...';
  static const String sessionExpiredNotice =
      'Sessiya muddati tugadi. Davom etish uchun qayta kiring.';

  // Server settings
  static const String serverSettings = 'Server sozlamalari';
  static const String serverUrlLabel = 'Server manzili (URL)';
  static const String serverUrlInvalid =
      'URL http:// yoki https:// bilan boshlanishi kerak';
  static const String resetToDefault = 'Asl holiga qaytarish';
  static const String checkConnection = 'Ulanishni tekshirish';
  static const String connectionSuccess = 'Serverga ulanish muvaffaqiyatli!';
  static const String connectionFailed = 'Serverga ulanib bo\'lmadi';
  static const String save = 'Saqlash';
  static const String cancel = 'Bekor qilish';

  // Roles
  static const String roleOwner = 'Do\'kon egasi';
  static const String roleCashier = 'Sotuvchi';

  // Navigation tabs (Cashier: 3, Owner: 5)
  static const String tabPos = 'Sotuv';
  static const String tabHistory = 'Tarix';
  static const String tabSync = 'Sinxron';
  static const String tabDashboard = 'Asosiy';
  static const String tabShoppingList = 'Bozorlik';
  static const String tabInventory = 'Ombor';
  static const String tabSettings = 'Sozlamalar';

  // Logout & Logout Guard
  static const String logout = 'Chiqish';
  static const String logoutConfirmTitle = 'Tizimdan chiqish';
  static const String logoutConfirmMessage =
      'Chiqishdan so\'ng qurilmadagi lokal ma\'lumotlar tozalanadi. Davom etasizmi?';
  static const String logoutBlockedTitle = 'Sinxronlanmagan ma\'lumotlar bor';
  static String logoutBlockedMessage(int count) =>
      'Qurilmada hali serverga yuborilmagan $count ta hodisa mavjud. '
      'Ma\'lumotlar yo\'qolmasligi uchun avval internetga ulanib sinxronlang.';
  static const String forceLogout = 'Majburiy chiqish';
  static const String understand = 'Tushunarli';

  // Errors
  static const String networkError =
      'Internet aloqasi yo\'q yoki server javob bermayapti.';
  static const String timeoutError = 'Serverdan javob kutish vaqti tugadi.';
  static const String invalidCredentials = 'Login yoki parol noto\'g\'ri.';
  static const String userInactive = 'Sizning hisobingiz bloklangan.';
  static const String rateLimitExceeded =
      'Juda ko\'p urinish. Biroz kutib qayta urinib ko\'ring.';
  static const String unknownError = 'Kutilmagan xatolik yuz berdi.';

  // Sync & Sync Center
  static const String syncingNow = 'Sinxronlanmoqda...';
  static const String syncedAll = 'Sinxronlandi';
  static const String offlineMode = 'Offline rejim';
  static String offlinePendingBanner(int count) =>
      count > 0
          ? 'Offline rejim • $count ta hodisa kutilmoqda'
          : 'Offline rejim';
  static String pendingBanner(int count) =>
      '$count ta hodisa sinxronlanishini kutmoqda';
  static String failedBanner(int count) =>
      '$count ta hodisada xatolik — ko\'rish uchun bosing';
  static const String syncNowButton = 'Hozir sinxronlash';
  static const String syncCenterEmpty = 'Barcha ma\'lumotlar sinxronlangan';
  static const String statusPending = 'Kutilmoqda';
  static const String statusFailed = 'Xatolik';
  static const String retryEvent = 'Qayta urinish';
  static const String deleteEvent = 'O\'chirish';
  static const String deleteEventConfirmTitle = 'Hodisani o\'chirish';
  static const String deleteEventConfirmMessage =
      'Ushbu xatolik bergan hodisani navbatdan butunlay o\'chirasizmi?';
  static const String lastSyncLabel = 'Oxirgi sinxronizatsiya';
  static const String neverSynced = 'Hali sinxronlanmagan';
  static const String pendingCountLabel = 'Kutilmoqda';
  static const String failedCountLabel = 'Xatoliklar';
  static const String onlineLabel = 'Onlayn';
  static const String offlineLabel = 'Oflayn';
}
