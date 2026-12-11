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

  // POS, Scanner & Dumb Scale
  static const String scannerOpen = 'Skaner';
  static const String scannerClose = 'Yopish';
  static const String scannerProductNotFound = 'Tovar topilmadi';
  static const String searchProductHint =
      'Shtrix-kod, PLU kod yoki nom bo\'yicha qidiring...';
  static const String quickPicksTitle = 'Tezkor tugmalar';
  static const String emptyCartMessage =
      'Savat bo\'sh. Skanerlang yoki mahsulot tanlang.';
  static const String checkoutButton = 'To\'lov';
  static const String finishSaleButton = 'Sotuvni yakunlash';
  static const String totalSumLabel = 'Jami summa';
  static const String paymentTypeLabel = 'To\'lov turi';
  static const String customerNoteLabel = 'Mijoz ismi / izoh (Nasiya)';
  static const String customerNoteHint = 'Masalan: Akmal aka';
  static const String cashReceivedLabel = 'Mijoz bergan pul';
  static const String changeDueLabel = 'Qaytim';
  static const String insufficientCash = 'Berilgan pul jami summadan kam';
  static const String negativeStockWarning =
      'Diqqat: ba\'zi tovarlar qoldig\'i manfiyga tushadi (sotuv davom etadi).';
  static const String saleCompleted = 'Sotuv yakunlandi!';
  static const String dumbScaleModePrice = 'Summa (so\'m)';
  static const String dumbScaleModeWeight = 'Og\'irlik (kg)';
  static const String addToCart = 'Savatga qo\'shish';

  // Sales History, Returns & Write-Off
  static const String salesHistoryEmpty = 'Hozircha sotuvlar yo\'q';
  static const String todayLabel = 'Bugun';
  static const String yesterdayLabel = 'Kecha';
  static const String returnAction = 'Qaytarish (Vozvrat)';
  static const String returnSuccess = 'Qaytarish rasmiylashtirildi!';
  static const String returnQuantityExceeded =
      'Qaytariladigan miqdor sotilgan miqdordan oshib ketdi';
  static const String returnSelectAtLeastOne =
      'Qaytarish uchun kamida bitta mahsulot miqdorini kiriting';
  static const String returnNoteHint = 'Qaytarish sababi (ixtiyoriy)';
  static const String writeOffTitle = 'Spisaniya';
  static const String writeOffReasonRequired =
      'Spisaniya sababini kiritish majburiy';
  static const String writeOffInvalidQty = 'Miqdor 0 dan katta bo\'lishi kerak';
  static const String writeOffSubmit = 'Spisaniya qilish';
  static const String writeOffSuccess = 'Spisaniya saqlandi!';
  static const List<String> writeOffQuickReasons = <String>[
    'Muddati o\'tgan',
    'Singan',
    'Uyga olindi',
  ];

  // Shopping List (Bozorlik), Stock Receipt (Kirim) & Stocktaking (Reviziya)
  static const String bozorlikEmpty = 'Hozircha bozorlik uchun tugayotgan tovar yo\'q';
  static const String bozorlikCachedBanner =
      'Offline keshdan ko\'rsatilmoqda (oxirgi yuklangan ro\'yxat)';
  static const String estimatedBudgetLabel = 'Taxminiy byudjet';
  static const String pickedTotalLabel = 'Tanlangan summa';
  static const String markPickedButton = 'Olindi';
  static String convertToReceiptButton(int count) =>
      'Omborga kirim qilish ($count ta tovar)';
  static const String receiptTitle = 'Kirim (Nakladnoy)';
  static const String supplierNoteHint = 'Yetkazib beruvchi / bozor (ixtiyoriy)';
  static const String receiptSavedSuccess = 'Kirim saqlandi va navbatga qo\'shildi!';
  static const String stocktakingTitle = 'Reviziya (Qoldiq tekshirish)';
  static const String systemStockLabel = 'Tizimdagi qoldiq';
  static const String actualStockLabel = 'Haqiqiy sanalgan miqdor';
  static const String diffLabel = 'Farq';
  static const String confirmAdjustmentButton = 'Reviziyani tasdiqlash';
  static const String adjustmentSuccess = 'Reviziya muvaffaqiyatli saqlandi!';
  static const String ownerOnlyActionError =
      'Bu amal faqat do\'kon egasi (owner) uchun ruxsat etilgan';

  // AI Invoice (Nakladnoy) OCR & Review
  static const String aiInvoiceScanButton = 'Yuk xati (AI)';
  static const String aiInvoicePickTitle = 'Yuk xatini rasmga olish';
  static const String aiInvoiceCameraOption = 'Kamera bilan rasmga olish';
  static const String aiInvoiceGalleryOption = 'Galereyadan tanlash';
  static const String aiInvoiceReviewTitle = 'Yuk xatini tekshirish';
  static const String aiInvoiceAnalyzing =
      'Yuk xati Gemini AI orqali tahlil qilinmoqda...';
  static const String aiInvoiceAddManual = 'Qo\'lda tovar qo\'shish';
  static const String aiInvoiceLinkProduct = 'Tovar tanlash';
  static const String aiInvoiceCreateProduct = 'Yangi tovar';
  static const String aiInvoiceConfirmSubmit = 'Tasdiqlab kirim';
  static const String aiInvoiceAddToReceipt = 'Ro\'yxatga';

  // Owner Catalog, Dashboard & Staff Management
  static const String newProductButton = 'Yangi tovar';
  static const String editProductTitle = 'Tovarni tahrirlash';
  static const String filterLowStock = 'Faqat kam qolganlar';
  static const String filterNegativeStock = 'Manfiy qoldiq';
  static const String totalRevenueLabel = 'Jami tushum';
  static const String totalCostLabel = 'Jami tannarx';
  static const String grossProfitLabel = 'Sof foyda';
  static const String salesCountLabel = 'Cheklar soni';
  static const String top10ProductsTitle = 'TOP-10 mahsulotlar';
  static const String negativeStockTitle = 'Manfiy qoldiqli tovarlar';
  static const String staffManagementTitle = 'Xodimlar (Sotuvchilar)';
  static const String newCashierButton = 'Yangi sotuvchi';
}
