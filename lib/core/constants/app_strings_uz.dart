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

  // Navigation tabs (Cashier: 4, Owner: 5)
  static const String tabPos = 'Sotuv';
  static const String tabHistory = 'Cheklar';
  static const String tabDebts = 'Nasiya';
  static const String tabSync = 'Sinxron';
  static const String tabDashboard = 'Asosiy';
  static const String tabShoppingList = 'Bozorlik';
  static const String tabInventory = 'Ombor';
  static const String tabSettings = 'Sozlamalar';

  // Logout & Logout Guard
  static const String accountMenuTooltip = 'Hisob menyusi';
  static const String lockSession = 'Sessiyani qulflash';
  static const String logout = 'Chiqish';
  static const String logoutConfirmTitle = 'Tizimdan chiqish';
  static const String logoutConfirmMessage =
      'Chiqsangiz, telefondagi vaqtinchalik ma\'lumotlar tozalanadi. Davom etasizmi?';
  static const String logoutBlockedTitle = 'Yuborilmagan sotuvlar bor';
  static String logoutBlockedMessage(int count) =>
      'Hali serverga ketmagan $count ta amal bor. Avval internetga ulanib saqlang.';
  static const String forceLogout = 'Baribir chiqish';
  static const String understand = 'Tushunarli';

  // Errors
  static const String networkError =
      'Internet yo\'q yoki server javob bermayapti.';
  static const String timeoutError =
      'Server javobi cho\'zilib ketdi. Qayta urining.';
  static const String invalidCredentials = 'Login yoki parol xato.';
  static const String userInactive = 'Hisobingiz vaqtincha bloklangan.';
  static const String rateLimitExceeded =
      'Juda ko\'p urinish. Bir daqiqadan keyin urinib ko\'ring.';
  static const String unknownError =
      'Xatolik yuz berdi. Qayta urinib ko\'ring.';

  // Sync & Sync Center
  static const String syncingNow = 'Saqlanmoqda...';
  static const String syncedAll = 'Barchasi saqlangan';
  static const String offlineMode = 'Oflayn rejim';
  static String offlinePendingBanner(int count) => count > 0
      ? 'Internet yo\'q • $count ta amal kutilmoqda'
      : 'Internet yo\'q (Oflayn rejim)';
  static String pendingBanner(int count) =>
      '$count ta amal serverga yuborilmoqda...';
  static const String draftRestored =
      'Qoralama tiklandi — oldingi kiritgan ma\'lumotlaringiz saqlandi.';
  static const String unstableNetworkLabel = 'Nostabil';
  static const String unstableBanner =
      'Internet aloqasi nostabil — qayta urinilmoqda';
  static String unstablePendingBanner(int count) => count > 0
      ? 'Internet nostabil • $count ta amal kutilmoqda'
      : unstableBanner;
  static String failedBanner(int count) =>
      '$count ta amal yuborilmadi — ko\'rish';
  static const String syncNowButton = 'Qayta yuborish';
  static const String syncCenterEmpty = 'Barchasi saqlangan';
  static const String statusPending = 'Kutilmoqda';
  static const String statusFailed = 'Xato';
  static const String retryEvent = 'Qayta yuborish';
  static const String deleteEvent = 'O\'chirish';
  static const String deleteEventConfirmTitle = 'Amalni o\'chirish';
  static const String deleteEventConfirmMessage =
      'Xatolik bergan bu amalni navbatdan o\'chirasizmi?';
  static const String lastSyncLabel = 'Oxirgi yangilanish';
  static const String neverSynced = 'Hali yo\'q';
  static const String pendingCountLabel = 'Kutilmoqda';
  static const String failedCountLabel = 'Xatolar';
  static const String onlineLabel = 'Onlayn';
  static const String offlineLabel = 'Oflayn';

  // POS, Scanner & Dumb Scale
  static const String scannerOpen = 'Skaner';
  static const String scannerClose = 'Yopish';
  static const String scannerProductNotFound = 'Tovar topilmadi';
  static const String searchProductHint = 'Nom, shtrix-kod yoki kod...';
  static const String quickPicksTitle = 'Tezkor tugmalar';
  static const String emptyCartMessage =
      'Savat bo\'sh. Skanerlang yoki tovar tanlang.';
  static const String checkoutButton = 'To\'lov';
  static const String finishSaleButton = 'Chekni yopish';
  static const String totalSumLabel = 'Jami';
  static const String paymentTypeLabel = 'To\'lov turi';
  static const String customerNoteLabel = 'Mijoz ismi / izoh';
  static const String customerNoteHint = 'Masalan: Akmal aka';
  static const String cashReceivedLabel = 'Mijoz bergan pul';
  static const String changeDueLabel = 'Qaytim';
  static const String insufficientCash = 'Berilgan pul kam';
  static const String negativeStockWarning =
      'Ba\'zi tovarlar qoldig\'i minusga o\'tadi (sotuv davom etadi).';
  static const String saleCompleted = 'Sotuv yakunlandi!';
  static const String dumbScaleModePrice = 'Summa (so\'m)';
  static const String dumbScaleModeWeight = 'Og\'irlik (kg)';
  static const String addToCart = 'Savatga';

  // Sales History, Returns & Write-Off
  static const String salesHistoryEmpty = 'Hozircha cheklar yo\'q';
  static const String todayLabel = 'Bugun';
  static const String yesterdayLabel = 'Kecha';
  static const String returnAction = 'Qaytarish';
  static const String returnSuccess = 'Qaytarish saqlandi!';
  static const String returnQuantityExceeded =
      'Qaytariladigan miqdor sotilganidan ko\'p';
  static const String returnSelectAtLeastOne =
      'Kamida bitta tovar miqdorini kiriting';
  static const String returnNoteHint = 'Sababi (ixtiyoriy)';
  static const String writeOffTitle = 'Hisobdan chiqarish';
  static const String writeOffReasonRequired = 'Sababini yozing';
  static const String writeOffInvalidQty = 'Miqdor 0 dan katta bo\'lsin';
  static const String writeOffSubmit = 'Tasdiqlash';
  static const String writeOffSuccess = 'Hisobdan chiqarish saqlandi!';
  static const List<String> writeOffQuickReasons = <String>[
    'Muddati o\'tgan',
    'Singan',
    'Uyga olindi',
  ];

  // Shopping List (Bozorlik), Stock Receipt (Kirim) & Stocktaking (Reviziya)
  static const String bozorlikEmpty = 'Tugayotgan tovarlar yo\'q';
  static const String bozorlikCachedBanner =
      'Oxirgi saqlangan ro\'yxat ko\'rsatilmoqda';
  static const String estimatedBudgetLabel = 'Taxminiy summa';
  static const String pickedTotalLabel = 'Olingan summa';
  static const String markPickedButton = 'Olindi';
  static String convertToReceiptShort(int count) => 'Kirim ($count)';
  static const String receiptTitle = 'Kirim';
  static const String supplierNoteHint =
      'Yetkazib beruvchi / bozor (ixtiyoriy)';
  static const String receiptSavedSuccess = 'Kirim saqlandi!';
  static const String stocktakingTitle = 'Reviziya';
  static const String systemStockLabel = 'Tizimdagi qoldiq';
  static const String actualStockLabel = 'Haqiqiy qoldiq';
  static const String diffLabel = 'Farq';
  static const String confirmAdjustmentButton = 'Tasdiqlash';
  static const String adjustmentSuccess = 'Reviziya saqlandi!';
  static const String ownerOnlyActionError =
      'Bu amal faqat do\'kon egasi uchun';

  // AI Invoice (Nakladnoy) OCR & Review
  static const String aiInvoiceScanButton = 'Yuk xati (AI)';
  static const String aiInvoicePickTitle = 'Yuk xatini rasmga olish';
  static const String aiInvoiceCameraOption = 'Kamera';
  static const String aiInvoiceGalleryOption = 'Galereya';
  static const String aiInvoiceReviewTitle = 'Yuk xatini tekshirish';
  static const String aiInvoiceAnalyzing = 'Yuk xati o\'qilmoqda...';
  static const String aiInvoiceAddManual = 'Qo\'lda qo\'shish';
  static const String aiInvoiceLinkProduct = 'Tovar tanlash';
  static const String aiInvoiceCreateProduct = 'Yangi tovar';
  static const String aiInvoiceConfirmSubmit = 'Tasdiqlab kirim';
  static const String aiInvoiceAddToReceipt = 'Ro\'yxatga';

  // Owner Catalog, Dashboard & Staff Management
  static const String newProductButton = 'Yangi tovar';
  static const String editProductTitle = 'Tovarni tahrirlash';
  static const String filterLowStock = 'Kam qolganlar';
  static const String filterNegativeStock = 'Manfiy qoldiq';
  static const String totalRevenueLabel = 'Tushum';
  static const String totalCostLabel = 'Tannarx';
  static const String netProfitLabel = 'Sof foyda';
  static const String grossProfitLabel = 'Yalpi foyda';
  static const String grossMarginLabel = 'Yalpi marja';
  static const String salesCountLabel = 'Cheklar';
  static const String top10ProductsTitle = 'TOP-10 mahsulotlar';
  static const String negativeStockTitle = 'Manfiy qoldiqli tovarlar';
  static const String staffManagementTitle = 'Xodimlar';
  static const String newCashierButton = 'Yangi sotuvchi';
  static const String myAccountTitle = 'Mening hisobim';
  static const String usernameAlreadyExists =
      'Bu foydalanuvchi nomi allaqachon band. Boshqa nom kiriting.';
  static const String currentPasswordRequired =
      'O\'z login yoki parolingizni o\'zgartirish uchun joriy parolni kiriting.';
  static const String invalidCurrentPassword = 'Joriy parol noto\'g\'ri.';
  static const String passwordUnchanged =
      'Yangi parol joriy paroldan farq qilishi kerak.';
  static const String cannotDeactivateSelf =
      'O\'z hisobingizni bloklab bo\'lmaydi.';
  static const String cannotDemoteSelf =
      'O\'z rolingizni o\'zgartirib bo\'lmaydi.';
  static const String tokenRevokedNotice =
      'Sessiya yakunlandi. Yangi parol bilan qayta kiring.';
}
