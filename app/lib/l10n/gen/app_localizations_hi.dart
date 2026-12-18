import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get actionRetry => 'पुनः प्रयास करें';

  @override
  String get actionCancel => 'रद्द करें';

  @override
  String get actionBack => 'वापस';

  @override
  String get actionDelete => 'हटाएँ';

  @override
  String get actionRestore => 'पुनर्स्थापित करें';

  @override
  String get actionView => 'देखें';

  @override
  String get actionUndo => 'पूर्ववत करें';

  @override
  String get actionCreate => 'बनाएँ';

  @override
  String get actionRename => 'नाम बदलें';

  @override
  String get actionDetails => 'विवरण';

  @override
  String get actionUpdate => 'अपडेट करें';

  @override
  String get actionTryAgain => 'फिर से कोशिश करें';

  @override
  String get actionOk => 'ठीक है';

  @override
  String get actionStartOver => 'फिर से शुरू करें';

  @override
  String get actionClose => 'बंद करें';

  @override
  String get commonFolder => 'फ़ोल्डर';

  @override
  String get commonFile => 'फ़ाइल';

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count आइटम',
      one: '1 आइटम',
    );
    return '$_temp0';
  }

  @override
  String filesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count फ़ाइलें',
      one: '1 फ़ाइल',
    );
    return '$_temp0';
  }

  @override
  String foldersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count फ़ोल्डर',
      one: '1 फ़ोल्डर',
    );
    return '$_temp0';
  }

  @override
  String get bootstrapOpeningSemantics => 'आपकी वॉल्ट खोली जा रही है';

  @override
  String get bootstrapUnlocking => 'आपकी वॉल्ट अनलॉक हो रही है';

  @override
  String get storageOpenFailureTitle => 'Orbit ऐप की स्टोरेज नहीं खोल सका';

  @override
  String get storageOpenFailureBody => 'थोड़ी जगह खाली करें या ऐप को फिर से शुरू करके दोबारा कोशिश करें।';

  @override
  String get shareAddFailed => 'वह फ़ाइल जोड़ी नहीं जा सकी।';

  @override
  String get addedToTransfers => 'ट्रांसफ़र में जोड़ा गया';

  @override
  String get bootstrapFailureTitle => 'Orbit आपकी वॉल्ट नहीं खोल सका';

  @override
  String get bootstrapRetrySemantics => 'वॉल्ट खोलने की फिर से कोशिश करें';

  @override
  String get bootstrapStartOverSemantics => 'फिर से शुरू करें और स्थानीय पहुँच हटाएँ';

  @override
  String get bootstrapStartOverRemoveSemantics => 'स्थानीय पहुँच हटाएँ और फिर से शुरू करें';

  @override
  String get startOverTitle => 'फिर से शुरू करें?';

  @override
  String get startOverDetailNoSession => 'इससे इस डिवाइस पर सहेजी गई कुंजी और Telegram सत्र का डेटा हट जाता है। वॉल्ट की फ़ाइलें तब तक रहती हैं जब तक आप वाक्यांश से पुनर्स्थापित न करें या ऐप स्टोरेज साफ़ न करें।';

  @override
  String get startOverDetailWithSession => 'इससे इस वॉल्ट का स्थानीय डेटा, सहेजी गई कुंजी और इस डिवाइस पर Telegram सत्र का डेटा हट जाता है। आप इसे बाद में अपने रिकवरी वाक्यांश से पुनर्स्थापित कर सकते हैं।';

  @override
  String get bootstrapFailureKeyRead => 'सहेजी गई वॉल्ट कुंजी पढ़ी नहीं जा सकी।';

  @override
  String get bootstrapFailureVaultRead => 'वॉल्ट की फ़ाइलें पढ़ी नहीं जा सकीं। फिर से कोशिश करें।';

  @override
  String get bootstrapFailureTelegramNotReady => 'Telegram तैयार नहीं है। फिर से कोशिश करें।';

  @override
  String get bootstrapFailureGeneric => 'वॉल्ट खोलते समय कुछ गलत हो गया।';

  @override
  String get bootstrapFailureVaultFolderMissing => 'स्थानीय वॉल्ट फ़ोल्डर नहीं मिला।';

  @override
  String get bootstrapFailureResetFailed => 'स्थानीय वॉल्ट रीसेट नहीं किया जा सका।';

  @override
  String get tabLibrary => 'लाइब्रेरी';

  @override
  String get tabRecent => 'हालिया';

  @override
  String get tabSettings => 'सेटिंग्स';

  @override
  String updateBannerTitle(String version) {
    return 'Orbit $version उपलब्ध है';
  }

  @override
  String get updateBannerDismissTooltip => 'अपडेट हटाएँ';

  @override
  String get transfersPillHint => 'ट्रांसफ़र खोलता है';

  @override
  String transfersPillLabel(int count, int percent) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count फ़ाइलें अपलोड हो रही हैं',
      one: '1 फ़ाइल अपलोड हो रही है',
    );
    return '$_temp0 · $percent%';
  }

  @override
  String get settingsAppearanceSection => 'दिखावट';

  @override
  String get themeSystem => 'सिस्टम';

  @override
  String get themeLight => 'हल्का';

  @override
  String get themeDark => 'गहरा';

  @override
  String get themeFollowingPhone => 'इस फ़ोन की सेटिंग का पालन हो रहा है। बदलने के लिए हल्का या गहरा चुनें।';

  @override
  String get themeDarkOn => 'Orbit में गहरे रंग चालू हैं।';

  @override
  String get themeLightOn => 'Orbit में हल्के रंग चालू हैं।';

  @override
  String get themeSaveFailed => 'दिखावट सहेजी नहीं जा सकी।';

  @override
  String get settingsLanguageSection => 'भाषा';

  @override
  String get languageSystem => 'सिस्टम';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSpanish => 'Español';

  @override
  String get languageHindi => 'हिन्दी';

  @override
  String get languageSaveFailed => 'भाषा सहेजी नहीं जा सकी।';

  @override
  String get settingsSecuritySection => 'सुरक्षा';

  @override
  String get recoveryPhraseTitle => 'रिकवरी वाक्यांश';

  @override
  String get settingsRecoveryPhraseSubtitle => 'इस वॉल्ट को पुनर्स्थापित करने वाले 24 शब्द दिखाएँ या कॉपी करें।';

  @override
  String get settingsLocalIndexTitle => 'स्थानीय इंडेक्स';

  @override
  String get settingsLocalIndexSubtitle => 'नाम, आकार और फ़ोल्डर इस फ़ोन की एन्क्रिप्टेड SQLCipher डेटाबेस में रहते हैं। फ़ाइलों की सामग्री सीलबंद रहती है।';

  @override
  String get settingsBackupSection => 'बैकअप';

  @override
  String get settingsBackupWifiTitle => 'केवल Wi-Fi';

  @override
  String get settingsBackupWifiSubtitle => 'केवल Wi-Fi से जुड़े रहने पर अपलोड करें।';

  @override
  String get settingsBackupWifiSemantics => 'केवल Wi-Fi अपलोड';

  @override
  String get settingsBackupChargingTitle => 'केवल चार्जिंग पर';

  @override
  String get settingsBackupChargingSubtitle => 'केवल चार्ज होने के दौरान अपलोड करें।';

  @override
  String get settingsBackupChargingSemantics => 'केवल चार्जिंग अपलोड';

  @override
  String get settingsBackupCameraTitle => 'कैमरा फ़ोल्डर';

  @override
  String get settingsBackupCameraNotSet => 'सेट नहीं है';

  @override
  String get settingsBackupCameraRemove => 'हटाएँ';

  @override
  String get settingsDataSection => 'डेटा';

  @override
  String get settingsTrashTitle => 'ट्रैश';

  @override
  String get settingsTrashSubtitle => 'आइटम पुनर्स्थापित करें या उन्हें हमेशा के लिए हटाएँ।';

  @override
  String get transfersTitle => 'ट्रांसफ़र';

  @override
  String get settingsTransfersSubtitle => 'अपलोड देखें, उन्हें रोकें या रद्द करें, और पूरी हुई फ़ाइलें जाँचें।';

  @override
  String get settingsExportTitle => 'डिक्रिप्टेड निर्यात करें';

  @override
  String get settingsExportSubtitleProgress => 'चुने गए फ़ोल्डर में फ़ाइलें लिखी जा रही हैं...';

  @override
  String get settingsExportSubtitle => 'हर फ़ाइल को आपकी चुनी हुई फ़ोल्डर में सादे टेक्स्ट के रूप में लिखें।';

  @override
  String get settingsVaultSection => 'वॉल्ट';

  @override
  String get settingsHealthTitle => 'स्वास्थ्य';

  @override
  String get settingsHealthSubtitle => 'जाँचें कि संग्रहीत हिस्से अब भी डिक्रिप्ट होते हैं।';

  @override
  String get settingsAboutSection => 'जानकारी';

  @override
  String get settingsUpdatesTitle => 'ऐप अपडेट';

  @override
  String get settingsWhereFilesTitle => 'फ़ाइलें कहाँ रहती हैं';

  @override
  String get settingsWhereFilesSubtitle => 'स्थानीय वॉल्ट इसी फ़ोन पर रहते हैं। सेटअप के दौरान Telegram से साइन इन करने पर एन्क्रिप्टेड फ़ाइलें आपके अपने चैनल में सहेजी जाती हैं।';

  @override
  String get settingsDesignGalleryTitle => 'डिज़ाइन गैलरी';

  @override
  String get settingsDesignGallerySubtitle => 'रंग, टाइप, बटन, चिप्स, टाइल्स और स्थितियाँ।';

  @override
  String get settingsSourceCodeTitle => 'सोर्स कोड';

  @override
  String get settingsMitTitle => 'MIT लाइसेंस';

  @override
  String get settingsMitSubtitle => 'Orbit MIT लाइसेंस के तहत जारी है। पूरा पाठ सोर्स रिपॉज़िटरी में मौजूद है।';

  @override
  String get settingsTelegramApiTitle => 'Telegram API';

  @override
  String get settingsTelegramApiSubtitle => 'Telegram साइन-इन में Telegram API का उपयोग होता है। Orbit का Telegram से कोई संबंध नहीं है और न ही उसे Telegram का समर्थन प्राप्त है।';

  @override
  String get settingsSourceCopied => 'सोर्स लिंक कॉपी हो गया।';

  @override
  String get folderPickerFailed => 'फ़ोल्डर चुनने वाला नहीं खुल सका।';

  @override
  String exportFailedCount(int exported, String path) {
    return '$path में $exported फ़ाइलें निर्यात की गईं।';
  }

  @override
  String exportFailedPartial(int exported, int failed) {
    return '$exported फ़ाइलें निर्यात की गईं। $failed लिखी नहीं जा सकीं।';
  }

  @override
  String get exportVaultFailed => 'वॉल्ट निर्यात नहीं किया जा सका।';

  @override
  String get cameraFolderSaveFailed => 'कैमरा फ़ोल्डर सहेजा नहीं जा सका।';

  @override
  String get updateStatusCheck => 'अपडेट जाँचें';

  @override
  String get updateStatusChecking => 'जाँच हो रही है...';

  @override
  String get updateStatusUpToDate => 'आप नवीनतम संस्करण पर हैं';

  @override
  String get updateStatusAvailableGeneric => 'अपडेट उपलब्ध है';

  @override
  String updateStatusAvailableVersion(String version) {
    return '$version तक अपडेट उपलब्ध है';
  }

  @override
  String get updateStatusDownloading => 'अपडेट डाउनलोड हो रहा है...';

  @override
  String get updateStatusDownloaded => 'अपडेट डाउनलोड हो गया';

  @override
  String get updateStatusAwaitingPermission => 'जारी रखने के लिए ऐप इंस्टॉल की अनुमति दें';

  @override
  String get updateStatusInstalling => 'इंस्टॉलर खोला जा रहा है...';

  @override
  String get updateStatusError => 'अपडेट जाँचे नहीं जा सके। दोबारा कोशिश करने के लिए टैप करें।';

  @override
  String get updateSheetTitle => 'Orbit अपडेट करें';

  @override
  String get updateWhatsNew => 'नया क्या है';

  @override
  String updateVersionOnly(String version) {
    return 'संस्करण $version';
  }

  @override
  String updateVersionFrom(String current, String version) {
    return 'संस्करण $current → $version';
  }

  @override
  String get updateChecking => 'अपडेट जाँचे जा रहे हैं...';

  @override
  String get updateUpToDate => 'आप नवीनतम संस्करण पर हैं।';

  @override
  String get updateCheckFailed => 'अपडेट जाँचे नहीं जा सके।';

  @override
  String get updateCheckPrompt => 'Orbit का नवीनतम रिलीज़ जाँचें।';

  @override
  String get updateReadyToInstall => 'अपडेट इंस्टॉल के लिए तैयार है।';

  @override
  String get updateInstall => 'इंस्टॉल करें';

  @override
  String get updatePermissionMessage => 'अगली स्क्रीन में Orbit को ऐप इंस्टॉल करने दें, फिर यहाँ वापस आएँ। इंस्टॉलेशन अपने आप जारी रहेगा।';

  @override
  String get updatePermissionSettings => 'अनुमति सेटिंग्स खोलें';

  @override
  String get updateInstalling => 'सिस्टम इंस्टॉलर खोला जा रहा है...';

  @override
  String get updateErrorFallback => 'Orbit अपडेट नहीं हो सका।';

  @override
  String updateDownloading(String received) {
    return 'डाउनलोड हो रहा है... $received';
  }

  @override
  String updateDownloadProgress(int percent, String received, String total) {
    return '$percent% · $total में से $received';
  }

  @override
  String get recoveryNoKey => 'इस डिवाइस पर कोई वॉल्ट कुंजी संग्रहीत नहीं है।';

  @override
  String get recoveryReadFailed => 'वॉल्ट कुंजी पढ़ी नहीं जा सकी। फिर से कोशिश करें।';

  @override
  String get recoveryReading => 'पढ़ा जा रहा है...';

  @override
  String get recoveryShowButton => 'रिकवरी वाक्यांश दिखाएँ';

  @override
  String get recoveryNeedWords => 'दूसरे फ़ोन पर वॉल्ट खोलने के लिए आपको ये शब्द चाहिए। Orbit आपके लिए इन्हें रीसेट नहीं कर सकता।';

  @override
  String get recoveryCopied => 'रिकवरी वाक्यांश कॉपी हो गया';

  @override
  String get recoveryCopy => 'रिकवरी वाक्यांश कॉपी करें';

  @override
  String get recoveryHide => 'रिकवरी वाक्यांश छिपाएँ';

  @override
  String get recoveryWarning => 'जिसके पास ये 24 शब्द हों, वह आपका वॉल्ट पढ़ सकता है। इन्हें निजी रखें और कभी साझा न करें।';

  @override
  String get onboardingCreateFailed => 'वॉल्ट बनाया नहीं जा सका। फिर से कोशिश करें।';

  @override
  String get onboardingPhraseReadFailed => 'वह वाक्यांश पढ़ा नहीं जा सका। फिर से कोशिश करें।';

  @override
  String get onboardingSaveKeyFailed => 'वॉल्ट कुंजी सहेजी नहीं जा सकी। फिर से कोशिश करें।';

  @override
  String get restoreErrorWrongWordCount => 'रिकवरी वाक्यांश में 24 शब्द होते हैं। गिनती जाँचें और फिर से कोशिश करें।';

  @override
  String get restoreErrorUnknownWord => 'इनमें से एक शब्द रिकवरी शब्द सूची में नहीं है।';

  @override
  String get restoreErrorBadChecksum => 'ये शब्द मान्य रिकवरी वाक्यांश नहीं बनाते।';

  @override
  String get welcomeTagline => 'आपकी निजी फ़ाइलें, आपके फ़ोन पर एन्क्रिप्टेड।';

  @override
  String get welcomeNoAccount => 'कोई खाता नहीं। कोई सर्वर नहीं।';

  @override
  String get welcomeCreateVault => 'वॉल्ट बनाएँ';

  @override
  String get welcomeCreatingVault => 'वॉल्ट बनाया जा रहा है...';

  @override
  String get welcomeRestoreVault => 'वॉल्ट पुनर्स्थापित करें';

  @override
  String get welcomeTelegramSignIn => 'Telegram से साइन इन करें';

  @override
  String get welcomeCreateVaultNote => 'वॉल्ट बनाने पर फ़ाइलें इसी फ़ोन में रहती हैं। अपने चैनल में रखने के लिए Telegram से साइन इन करें। आपका रिकवरी वाक्यांश सेटिंग्स में हमेशा उपलब्ध रहता है।';

  @override
  String get restoreBackTooltip => 'स्वागत पर वापस जाएँ';

  @override
  String get restoreTitle => 'वॉल्ट पुनर्स्थापित करें';

  @override
  String get restoreSubtitle => 'इस वॉल्ट को बनाते समय सहेजा गया 24 शब्दों का रिकवरी वाक्यांश दर्ज करें।';

  @override
  String get restorePhraseHelper => '24 शब्द, स्पेस से अलग।';

  @override
  String get restoringVault => 'वॉल्ट पुनर्स्थापित हो रहा है...';

  @override
  String get restoreTelegramConnectedDetail => 'Telegram खाता जुड़ गया। अपना वॉल्ट खोलने के लिए पुनर्स्थापित करें।';

  @override
  String get restoreTelegramConnectDetail => 'Telegram चैनल में सहेजा है? पहले वही खाता जोड़ें, फिर अपना वाक्यांश दर्ज करें।';

  @override
  String get restoreTelegramConnected => 'Telegram जुड़ गया';

  @override
  String get restoreTelegramConnect => 'Telegram खाता जोड़ें';

  @override
  String get telegramFilledFromClipboard => 'क्लिपबोर्ड से भरा गया।';

  @override
  String get telegramBrowserFailed => 'ब्राउज़र नहीं खुल सका। my.telegram.org/apps पर जाएँ';

  @override
  String get telegramCouldNotContinue => 'Telegram आगे नहीं बढ़ सका। फिर से कोशिश करें।';

  @override
  String get telegramEnterApiId => 'मान्य API ID दर्ज करें।';

  @override
  String get telegramEnterApiHash => 'अपना API हैश दर्ज करें।';

  @override
  String get telegramMissingCredentials => 'Telegram साइन-इन में ऐप की क्रेडेंशियल्स नहीं हैं।';

  @override
  String get telegramSaveCredentialsFailed => 'आपकी Telegram क्रेडेंशियल्स सहेजी नहीं जा सकीं। फिर से कोशिश करें।';

  @override
  String get telegramEnterPhone => 'अपना फ़ोन नंबर दर्ज करें।';

  @override
  String get telegramEnterCode => 'Telegram द्वारा भेजा गया कोड दर्ज करें।';

  @override
  String get telegramCodeResent => 'कोड फिर से भेजा गया। Telegram देखें।';

  @override
  String get telegramEnterPassword => 'अपना पासवर्ड दर्ज करें।';

  @override
  String get telegramOtherDeviceTitle => 'दूसरे तरीके से साइन इन करें';

  @override
  String get telegramOtherDeviceMessage => 'QR साइन-इन अभी समर्थित नहीं है। वापस जाकर फ़ोन कोड से साइन इन करें।';

  @override
  String get telegramRegistrationTitle => 'पंजीकरण ज़रूरी है';

  @override
  String get telegramRegistrationMessage => 'Telegram ने इस नंबर को पंजीकृत करने के लिए कहा है। यह संस्करण पंजीकरण पूरा नहीं कर सकता। वापस जाकर दूसरा नंबर आज़माएँ।';

  @override
  String get telegramFinishingSignIn => 'साइन-इन पूरा हो रहा है...';

  @override
  String get telegramSignInEndedTitle => 'Telegram साइन-इन समाप्त हो गया';

  @override
  String get telegramSignInEndedMessage => 'यह साइन-इन प्रयास समाप्त हो गया। वापस जाकर फिर से कोशिश करें।';

  @override
  String get telegramConnecting => 'Telegram से कनेक्ट हो रहा है...';

  @override
  String get telegramCredentialsSubtitle => 'Orbit एक एन्क्रिप्टेड वॉल्ट को आपके स्वयं के चैनल में रखने के लिए Telegram API का उपयोग करता है। Orbit का Telegram से कोई संबंध नहीं है।';

  @override
  String get telegramOpenApiPage => 'my.telegram.org खोलें';

  @override
  String get telegramApiSteps => '1. ब्राउज़र में साइन इन करें।\n2. API development tools खोलें और एक ऐप बनाएँ।\n3. API ID कॉपी करें, फिर API hash। लौटने पर Orbit बॉक्स भर देता है।';

  @override
  String get telegramApiIdLabel => 'API ID';

  @override
  String get telegramApiHashLabel => 'API हैश';

  @override
  String get telegramApiFreeNote => 'अपने ऐप के लिए ये मुफ़्त में my.telegram.org से लें';

  @override
  String get telegramContinue => 'आगे बढ़ें';

  @override
  String get telegramPhoneTitle => 'अपना फ़ोन नंबर दर्ज करें';

  @override
  String get telegramPhoneSubtitle => 'Telegram इस नंबर पर एक कोड भेजता है।';

  @override
  String get telegramPhoneLabel => 'फ़ोन नंबर';

  @override
  String get telegramSendCode => 'कोड भेजें';

  @override
  String get telegramCodeTitle => 'कोड दर्ज करें';

  @override
  String get telegramCodeSubtitle => 'Telegram द्वारा भेजा गया कोड टाइप करें।';

  @override
  String get telegramCodeLabel => 'कोड';

  @override
  String get telegramResendCode => 'कोड फिर से भेजें';

  @override
  String get telegramVerifyCode => 'कोड सत्यापित करें';

  @override
  String get telegramPasswordTitle => 'अपना पासवर्ड दर्ज करें';

  @override
  String get telegramPasswordSubtitle => 'आपके खाते में दो-चरणीय पासवर्ड है।';

  @override
  String telegramPasswordHint(String hint) {
    return 'संकेत: $hint';
  }

  @override
  String get telegramPasswordLabel => 'पासवर्ड';

  @override
  String get telegramSignInButton => 'साइन इन करें';

  @override
  String get telegramConnectingButton => 'कनेक्ट हो रहा है...';

  @override
  String get libraryImportTooltip => 'फ़ाइल इम्पोर्ट करें';

  @override
  String get libraryImport => 'इम्पोर्ट करें';

  @override
  String get libraryLoadMoreFailed => 'और लोड नहीं हो सका। दोबारा कोशिश करने के लिए टैप करें।';

  @override
  String get libraryOptionsTooltip => 'लाइब्रेरी विकल्प';

  @override
  String get libraryNewFolder => 'नया फ़ोल्डर';

  @override
  String get libraryRewindThisFolder => 'इस फ़ोल्डर को रीवाइंड करें';

  @override
  String get librarySearchTooltip => 'खोजें';

  @override
  String get librarySearchPlaceholder => 'फ़ाइलें खोजें';

  @override
  String get libraryEncryptedOnPhone => 'इस फ़ोन पर एन्क्रिप्टेड';

  @override
  String libraryEncryptedSemantics(String files, String folders) {
    return 'इस फ़ोन पर एन्क्रिप्टेड, $files, $folders। स्वास्थ्य खोलता है।';
  }

  @override
  String libraryCategorySemantics(String label, String count, String page) {
    return '$label, $count। $page पृष्ठ खोलता है।';
  }

  @override
  String get libraryShowListTooltip => 'सूची दिखाएँ';

  @override
  String get libraryShowGridTooltip => 'ग्रिड दिखाएँ';

  @override
  String get libraryVaultOpenFailed => 'सहेजा गया वॉल्ट नहीं खुल सका।';

  @override
  String get libraryLoadFailed => 'लाइब्रेरी लोड नहीं हो सकी।';

  @override
  String get libraryEmptyTitle => 'अभी यहाँ कुछ नहीं है';

  @override
  String get libraryEmptyBody => 'फ़ाइलें जोड़ने के लिए इम्पोर्ट करें पर टैप करें। सहेजने से पहले उन्हें इसी फ़ोन पर एन्क्रिप्ट किया जाता है, इसलिए आपका फ़ोल्डर इस डिवाइस पर निजी रहता है।';

  @override
  String libraryMoreActionsTooltip(String name) {
    return '$name के लिए और विकल्प';
  }

  @override
  String get librarySaveCopy => 'कॉपी सहेजें';

  @override
  String get libraryRenameNameLabel => 'नाम';

  @override
  String get libraryRenamed => 'नाम बदल गया।';

  @override
  String get libraryRenameFailed => 'उस आइटम का नाम नहीं बदला जा सका।';

  @override
  String get librarySaveCopyDialogTitle => 'कॉपी यहाँ सहेजें';

  @override
  String librarySaved(String name) {
    return '$name सहेजी गई।';
  }

  @override
  String get librarySaveFailed => 'वह फ़ाइल सहेजी नहीं जा सकी।';

  @override
  String get libraryFilePickerFailed => 'फ़ाइल चुनने वाला नहीं खुल सका।';

  @override
  String get libraryCouldNotReadFile => 'वह फ़ाइल पढ़ी नहीं जा सकी।';

  @override
  String libraryAddedFiles(int added) {
    return 'ट्रांसफ़र में $added फ़ाइलें जोड़ी गईं';
  }

  @override
  String libraryAddedSomeFiles(int added, int total) {
    return 'ट्रांसफ़र में $total में से $added फ़ाइलें जोड़ी गईं';
  }

  @override
  String get libraryFolderNameLabel => 'फ़ोल्डर का नाम';

  @override
  String get libraryFolderCreated => 'फ़ोल्डर बन गया।';

  @override
  String get libraryFolderCreateFailed => 'फ़ोल्डर नहीं बनाया जा सका।';

  @override
  String get movedToTrash => 'ट्रैश में भेजा गया।';

  @override
  String get libraryDeleteFailed => 'वह आइटम हटाया नहीं जा सका।';

  @override
  String libraryRestored(String name) {
    return '$name पुनर्स्थापित किया गया।';
  }

  @override
  String get libraryRestoreFailed => 'वह आइटम पुनर्स्थापित नहीं किया जा सका।';

  @override
  String get detailsType => 'प्रकार';

  @override
  String get detailsSize => 'आकार';

  @override
  String get detailsLocation => 'स्थान';

  @override
  String get detailsModified => 'संशोधित';

  @override
  String get detailsStored => 'संग्रहित';

  @override
  String get detailsEncryptedBeforeStorage => 'सहेजने से पहले एन्क्रिप्टेड';

  @override
  String detailsFileType(String type) {
    return '$type फ़ाइल';
  }

  @override
  String get categoryLoadFailedTitle => 'फ़ाइलें लोड नहीं हो सकीं';

  @override
  String get categoryLoadFailedBody => 'इस फ़ोन पर लाइब्रेरी नहीं पढ़ी जा सकी। फिर से कोशिश करें।';

  @override
  String get categoryBackToLibrary => 'लाइब्रेरी पर वापस जाएँ';

  @override
  String get categoryEmptyBody => 'इस श्रेणी की फ़ाइलें आपके सभी फ़ोल्डरों से यहाँ दिखती हैं, सबसे नई पहले।';

  @override
  String get categoryEmptyImages => 'अभी कोई तस्वीर नहीं';

  @override
  String get categoryEmptyVideos => 'अभी कोई वीडियो नहीं';

  @override
  String get categoryEmptyAudio => 'अभी कोई ऑडियो नहीं';

  @override
  String get categoryEmptyDocuments => 'अभी कोई दस्तावेज़ नहीं';

  @override
  String get categoryEmptyOther => 'अभी कोई अन्य फ़ाइल नहीं';

  @override
  String get categoryEmptyAll => 'अभी कोई फ़ाइल नहीं';

  @override
  String get categoryToday => 'आज';

  @override
  String get categoryYesterday => 'बीता कल';

  @override
  String get recentEarlier => 'पहले';

  @override
  String daysAgo(int days) {
    return '$days दिन पहले';
  }

  @override
  String get monthJan => 'जन॰';

  @override
  String get monthFeb => 'फ़र॰';

  @override
  String get monthMar => 'मार्च';

  @override
  String get monthApr => 'अप्रैल';

  @override
  String get monthMay => 'मई';

  @override
  String get monthJun => 'जून';

  @override
  String get monthJul => 'जुल॰';

  @override
  String get monthAug => 'अग॰';

  @override
  String get monthSep => 'सित॰';

  @override
  String get monthOct => 'अक्तू॰';

  @override
  String get monthNov => 'नव॰';

  @override
  String get monthDec => 'दिस॰';

  @override
  String get recentLoadFailed => 'हालिया फ़ाइलें लोड नहीं हो सकीं।';

  @override
  String get recentEmptyTitle => 'कोई हालिया फ़ाइल नहीं';

  @override
  String get recentEmptyBody => 'आपकी हर इम्पोर्ट की गई फ़ाइल आपके सभी फ़ोल्डरों से यहाँ दिखती है, सबसे नई पहले।';

  @override
  String get recentBrowseLibrary => 'लाइब्रेरी देखें';

  @override
  String get searchHint => 'नाम खोजें';

  @override
  String get searchClearTooltip => 'खोज साफ़ करें';

  @override
  String get searchEmptyTitle => 'अपनी वॉल्ट में खोजें';

  @override
  String get searchEmptyBody => 'खोजने के लिए नाम लिखें। मिलान इसी फ़ोन पर रहता है।';

  @override
  String get searchRecent => 'हालिया खोजें';

  @override
  String get searchFailedTitle => 'खोज नहीं हो सकी।';

  @override
  String get searchFailedBody => 'थोड़ी देर में फिर से कोशिश करें।';

  @override
  String get searchNoMatchesTitle => 'कोई मिलान नहीं।';

  @override
  String get searchNoMatchesBody => 'छोटा प्रीफ़िक्स या दूसरा नाम आज़माएँ।';

  @override
  String get trashLoadFailed => 'ट्रैश लोड नहीं हो सका।';

  @override
  String get trashEmptyTitle => 'ट्रैश खाली है।';

  @override
  String get trashEmptyBody => 'हटाई गई फ़ाइलें आपके पुनर्स्थापित करने या हमेशा के लिए हटाने तक यहाँ रहती हैं।';

  @override
  String get trashPurge => 'हमेशा के लिए हटाएँ';

  @override
  String get trashDeleteConfirmTitle => 'हमेशा के लिए हटाएँ?';

  @override
  String trashDeleteConfirmBody(String name) {
    return '$name और उसके अंदर की सब कुछ हट जाएगी। इसे पूर्ववत नहीं किया जा सकता।';
  }

  @override
  String trashDeleted(String name) {
    return '$name हटा दिया गया।';
  }

  @override
  String get trashPurgeFailed => 'वह आइटम हमेशा के लिए हटाया नहीं जा सका।';

  @override
  String get rewindTitle => 'रीवाइंड';

  @override
  String get rewindLoadFailed => 'इतिहास लोड नहीं हो सका।';

  @override
  String get rewindEmptyTitle => 'अभी कोई इतिहास नहीं।';

  @override
  String get rewindEmptyBody => 'इस फ़ोल्डर में किए गए बदलाव यहाँ दिखाई देंगे।';

  @override
  String get rewindNothingAtTime => 'इस समय इस फ़ोल्डर में कुछ नहीं था।';

  @override
  String get rewindRestoreName => 'नाम पुनर्स्थापित करें';

  @override
  String get rewindDeleted => 'हटाया गया';

  @override
  String rewindRenamedTo(String name) {
    return 'नाम बदलकर $name कर दिया गया।';
  }

  @override
  String get rewindRenameFailed => 'उस आइटम का नाम नहीं बदला जा सका।';

  @override
  String get healthRepairNone => 'कोई भी हिस्सा ठीक नहीं हो सका। पैरिटी गायब या खराब हो सकती है।';

  @override
  String get healthRepairedOne => 'पैरिटी से 1 हिस्सा ठीक किया गया।';

  @override
  String healthRepairedMany(int count) {
    return 'पैरिटी से $count हिस्से ठीक किए गए।';
  }

  @override
  String get healthRepairFailed => 'मरम्मत पूरी नहीं हो सकी। फिर से कोशिश करें।';

  @override
  String get healthUnknownFile => 'अज्ञात फ़ाइल';

  @override
  String get healthScanningButton => 'जाँच हो रही है...';

  @override
  String get healthScanAgain => 'फिर से जाँचें';

  @override
  String get healthPartsChecked => 'जाँचे गए हिस्से';

  @override
  String get healthMissing => 'गायब';

  @override
  String get healthUnreadable => 'अपठनीय';

  @override
  String get healthMissingStatus => 'गायब';

  @override
  String get healthUnreadableStatus => 'अपठनीय';

  @override
  String get healthIssuesSection => 'समस्याएँ';

  @override
  String get healthParityInfo => 'Orbit बहु-भाग फ़ाइलों के लिए पैरिटी रखता है। मरम्मत बचे हुए हिस्सों और पैरिटी से गायब हिस्सा फिर से बनाती है। अगर पैरिटी गायब है या बहुत सारे हिस्से नहीं हैं, तो Orbit बता देता है और कुछ नहीं बदलता।';

  @override
  String get healthRepairing => 'मरम्मत हो रही है...';

  @override
  String get healthRepairButton => 'गायब हिस्से ठीक करें';

  @override
  String get healthStatusFailed => 'जाँच पूरी नहीं हो सकी। फिर से कोशिश करें।';

  @override
  String get healthStatusChecking => 'संग्रहीत हिस्से जाँचे जा रहे हैं...';

  @override
  String get healthStatusNotChecked => 'अभी जाँचा नहीं गया।';

  @override
  String get healthStatusNothingToCheck => 'अभी जाँचने के लिए कुछ नहीं है।';

  @override
  String get healthStatusAllIntact => 'जाँचे गए सभी हिस्से सही हैं।';

  @override
  String get healthStatusOneNeedsAttention => '1 हिस्से पर ध्यान देने की ज़रूरत है।';

  @override
  String healthStatusManyNeedAttention(int count) {
    return '$count हिस्सों पर ध्यान देने की ज़रूरत है।';
  }

  @override
  String get healthLastCheckedReading => 'केवल स्थानीय सिफ़रटेक्स्ट पढ़ा जा रहा है।';

  @override
  String get healthLastCheckedImportThenScan => 'एक फ़ाइल इम्पोर्ट करें, फिर से जाँचें।';

  @override
  String healthLastChecked(String time) {
    return 'आख़िरी जाँच $time';
  }

  @override
  String get healthRingSemanticsNoParts => 'वॉल्ट स्वास्थ्य, कोई हिस्सा जाँचा नहीं गया';

  @override
  String healthRingSemanticsPercent(int percent) {
    return 'वॉल्ट स्वास्थ्य, $percent प्रतिशत सत्यापित';
  }

  @override
  String get healthVerified => 'सत्यापित';

  @override
  String healthPartStatus(int number, String status) {
    return 'हिस्सा $number · $status';
  }

  @override
  String healthPartStatusWithDetail(int number, String status, String detail) {
    return 'हिस्सा $number · $status · $detail';
  }

  @override
  String get viewerOpenFailed => 'यह फ़ाइल नहीं खुल सकी।';

  @override
  String get viewerOpeningFile => 'फ़ाइल खोली जा रही है';

  @override
  String get viewerShowImageFailed => 'यह तस्वीर नहीं दिखाई जा सकी।';

  @override
  String get viewerReadFileFailed => 'यह फ़ाइल पढ़ी नहीं जा सकी।';

  @override
  String get viewerReadingDocument => 'दस्तावेज़ पढ़ा जा रहा है';

  @override
  String get viewerPreviousImage => 'पिछली तस्वीर';

  @override
  String get viewerNextImage => 'अगली तस्वीर';

  @override
  String get viewerDoubleTapZoom => 'ज़ूम करने के लिए दो बार टैप करें';

  @override
  String get viewerResetZoom => 'ज़ूम रीसेट करें';

  @override
  String viewerPageIndicator(int current, int total) {
    return '$total में से $current';
  }

  @override
  String viewerPageSemantics(int current, int total, String name) {
    return '$total में से तस्वीर $current, $name';
  }

  @override
  String get viewerDeleteFailed => 'वह फ़ाइल हटाई नहीं जा सकी।';

  @override
  String get viewerRestoreFailed => 'वह फ़ाइल पुनर्स्थापित नहीं की जा सकी।';

  @override
  String transfersActiveCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count सक्रिय',
      one: '1 सक्रिय',
    );
    return '$_temp0';
  }

  @override
  String get transfersLoadFailed => 'ट्रांसफ़र लोड नहीं हो सके।';

  @override
  String get transfersEmptyTitle => 'कुछ भी ट्रांज़िट में नहीं है';

  @override
  String get transfersEmptyBody => 'आपकी इम्पोर्ट की गई फ़ाइलें यहाँ दिखती हैं। Orbit खुला रहने पर अपलोड चलते हैं और इस स्क्रीन से बाहर जाने पर भी अपनी जगह बनाए रखते हैं।';

  @override
  String get transfersBrowseLibrary => 'लाइब्रेरी देखें';

  @override
  String get transfersActionUnavailable => 'यह क्रिया अभी उपलब्ध नहीं है।';

  @override
  String get transfersCompletedSection => 'पूर्ण';

  @override
  String get transfersPreparing => 'तैयार हो रहा है';

  @override
  String get transfersStateUploading => 'अपलोड हो रहा है';

  @override
  String get transfersStateWaiting => 'प्रतीक्षा में';

  @override
  String get transfersStatePaused => 'रुका हुआ';

  @override
  String get transfersStateFailed => 'विफल';

  @override
  String get transfersStateComplete => 'पूर्ण';

  @override
  String get transfersStateCancelled => 'रद्द';

  @override
  String get transfersEstimating => 'अनुमान लगाया जा रहा है';

  @override
  String transfersSpeedLeft(String speed, String eta) {
    return '$speed · $eta बाकी';
  }

  @override
  String transfersPartsProgress(int done, int total) {
    return '$total में से $done हिस्से';
  }

  @override
  String transfersBytesProgress(String done, String total) {
    return '$total में से $done';
  }

  @override
  String get transfersPausing => 'रोका जा रहा है…';

  @override
  String get transfersResuming => 'फिर से शुरू हो रहा है…';

  @override
  String get transfersCancelling => 'रद्द किया जा रहा है…';

  @override
  String get transfersRetrying => 'फिर से कोशिश हो रही है…';

  @override
  String get transfersPrioritizing => 'प्राथमिकता दी जा रही है…';

  @override
  String get transferPause => 'रोकें';

  @override
  String get transferResume => 'फिर से शुरू करें';

  @override
  String get transferPrioritize => 'प्राथमिकता दें';

  @override
  String transferCancelSemantics(String name) {
    return '$name का अपलोड रद्द करें';
  }

  @override
  String transferPauseSemantics(String name) {
    return '$name का अपलोड रोकें';
  }

  @override
  String transferPrioritizeSemantics(String name) {
    return '$name के अपलोड को प्राथमिकता दें';
  }

  @override
  String transferResumeSemantics(String name) {
    return '$name का अपलोड फिर से शुरू करें';
  }

  @override
  String transferRetrySemantics(String name) {
    return '$name का अपलोड फिर से आज़माएँ';
  }

  @override
  String get filterAll => 'सभी';

  @override
  String get filterImages => 'तस्वीरें';

  @override
  String get filterVideos => 'वीडियो';

  @override
  String get filterAudio => 'ऑडियो';

  @override
  String get filterDocuments => 'दस्तावेज़';

  @override
  String get filterOther => 'अन्य';

  @override
  String get settingsOcrTitle => 'डिवाइस पर OCR';

  @override
  String get settingsOcrSubtitle => 'इस फ़ोन पर फ़ोटो और PDF में टेक्स्ट पहचानें. टेक्स्ट और टैग आपकी एन्क्रिप्टेड डेटाबेस में रहते हैं और कुछ भी सर्वर पर नहीं भेजा जाता.';

  @override
  String get settingsOcrSemantics => 'डिवाइस पर OCR';

  @override
  String get settingsOcrSaveFailed => 'OCR सेटिंग सेव नहीं हो सकी.';

  @override
  String get settingsResilienceSection => 'लचीलापन';

  @override
  String get settingsResilientTitle => 'लचीला मोड';

  @override
  String get settingsResilientSubtitle => 'गुम हिस्सों को फिर से बनाने के लिए एन्क्रिप्टेड पैरिटी शार्ड्स को दूसरे निजी Telegram चैनल में रखता है. Telegram-आधारित वॉल्ट के लिए उपलब्ध. लागू करने के लिए वॉल्ट को फिर से खोलें.';

  @override
  String get settingsResilientSemantics => 'लचीला मोड';

  @override
  String get settingsResilientSaveFailed => 'लचीले मोड की सेटिंग सेव नहीं हो सकी.';

  @override
  String get viewerOcrTooltip => 'टेक्स्ट पहचानें';

  @override
  String get ocrSheetTitle => 'डिवाइस पर OCR';

  @override
  String get ocrNotice => 'यह इस फ़ोन पर चलता है. पहचाना गया टेक्स्ट और टैग आपकी एन्क्रिप्टेड वॉल्ट डेटाबेस में ही रहते हैं.';

  @override
  String get ocrScanning => 'इस डिवाइस पर टेक्स्ट पढ़ा जा रहा है...';

  @override
  String get ocrUnavailable => 'इस डिवाइस पर OCR उपलब्ध नहीं है.';

  @override
  String get ocrFailed => 'इस फ़ाइल से टेक्स्ट नहीं पढ़ा जा सका.';

  @override
  String get ocrEmpty => 'इस फ़ाइल में कोई टेक्स्ट नहीं मिला.';

  @override
  String get ocrBusy => 'OCR पहले से चल रहा है.';

  @override
  String get ocrRecognizedText => 'पहचाना गया टेक्स्ट';

  @override
  String get ocrTagsLabel => 'टैग';

  @override
  String get ocrTagFieldHint => 'टैग जोड़ें';

  @override
  String get ocrTagAddTooltip => 'टैग जोड़ें';

  @override
  String ocrRemoveTagSemantics(String tag) {
    return 'टैग $tag हटाएँ';
  }

  @override
  String get ocrScanAgain => 'फिर से स्कैन करें';

  @override
  String get ocrSaveFailed => 'इस फ़ोन पर टैग सेव नहीं हो सके.';

  @override
  String get ocrSave => 'सेव करें';

  @override
  String get ocrSaved => 'इस फ़ोन पर सेव हो गया.';
}
