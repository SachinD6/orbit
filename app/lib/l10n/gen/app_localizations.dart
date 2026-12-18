import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_hi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es'),
    Locale('hi')
  ];

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get actionRestore;

  /// No description provided for @actionView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get actionView;

  /// No description provided for @actionUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get actionUndo;

  /// No description provided for @actionCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get actionCreate;

  /// No description provided for @actionRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get actionRename;

  /// No description provided for @actionDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get actionDetails;

  /// No description provided for @actionUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get actionUpdate;

  /// No description provided for @actionTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get actionTryAgain;

  /// No description provided for @actionOk.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get actionOk;

  /// No description provided for @actionStartOver.
  ///
  /// In en, this message translates to:
  /// **'Start over'**
  String get actionStartOver;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @commonFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get commonFolder;

  /// No description provided for @commonFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get commonFile;

  /// No description provided for @itemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}}'**
  String itemsCount(int count);

  /// No description provided for @filesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String filesCount(int count);

  /// No description provided for @foldersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 folder} other{{count} folders}}'**
  String foldersCount(int count);

  /// No description provided for @bootstrapOpeningSemantics.
  ///
  /// In en, this message translates to:
  /// **'Opening your vault'**
  String get bootstrapOpeningSemantics;

  /// No description provided for @bootstrapUnlocking.
  ///
  /// In en, this message translates to:
  /// **'Unlocking your vault'**
  String get bootstrapUnlocking;

  /// No description provided for @storageOpenFailureTitle.
  ///
  /// In en, this message translates to:
  /// **'Orbit could not open app storage'**
  String get storageOpenFailureTitle;

  /// No description provided for @storageOpenFailureBody.
  ///
  /// In en, this message translates to:
  /// **'Free up a little space or restart the app, then try again.'**
  String get storageOpenFailureBody;

  /// No description provided for @shareAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not add that file.'**
  String get shareAddFailed;

  /// No description provided for @addedToTransfers.
  ///
  /// In en, this message translates to:
  /// **'Added to Transfers'**
  String get addedToTransfers;

  /// No description provided for @bootstrapFailureTitle.
  ///
  /// In en, this message translates to:
  /// **'Orbit could not open your vault'**
  String get bootstrapFailureTitle;

  /// No description provided for @bootstrapRetrySemantics.
  ///
  /// In en, this message translates to:
  /// **'Retry opening the vault'**
  String get bootstrapRetrySemantics;

  /// No description provided for @bootstrapStartOverSemantics.
  ///
  /// In en, this message translates to:
  /// **'Start over and remove local access'**
  String get bootstrapStartOverSemantics;

  /// No description provided for @bootstrapStartOverRemoveSemantics.
  ///
  /// In en, this message translates to:
  /// **'Remove local access and start over'**
  String get bootstrapStartOverRemoveSemantics;

  /// No description provided for @startOverTitle.
  ///
  /// In en, this message translates to:
  /// **'Start over?'**
  String get startOverTitle;

  /// No description provided for @startOverDetailNoSession.
  ///
  /// In en, this message translates to:
  /// **'This removes the saved key and Telegram session data on this device. Vault files stay until you restore a phrase or clear app storage.'**
  String get startOverDetailNoSession;

  /// No description provided for @startOverDetailWithSession.
  ///
  /// In en, this message translates to:
  /// **'This deletes this vault’s local data, the saved key, and Telegram session data on this device. You can restore it later with your recovery phrase.'**
  String get startOverDetailWithSession;

  /// No description provided for @bootstrapFailureKeyRead.
  ///
  /// In en, this message translates to:
  /// **'The saved vault key could not be read.'**
  String get bootstrapFailureKeyRead;

  /// No description provided for @bootstrapFailureVaultRead.
  ///
  /// In en, this message translates to:
  /// **'The vault files could not be read. Try again.'**
  String get bootstrapFailureVaultRead;

  /// No description provided for @bootstrapFailureTelegramNotReady.
  ///
  /// In en, this message translates to:
  /// **'Telegram is not ready. Try again.'**
  String get bootstrapFailureTelegramNotReady;

  /// No description provided for @bootstrapFailureGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong while opening the vault.'**
  String get bootstrapFailureGeneric;

  /// No description provided for @bootstrapFailureVaultFolderMissing.
  ///
  /// In en, this message translates to:
  /// **'The local vault folder could not be found.'**
  String get bootstrapFailureVaultFolderMissing;

  /// No description provided for @bootstrapFailureResetFailed.
  ///
  /// In en, this message translates to:
  /// **'The local vault could not be reset.'**
  String get bootstrapFailureResetFailed;

  /// No description provided for @tabLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get tabLibrary;

  /// No description provided for @tabRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get tabRecent;

  /// No description provided for @tabSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// No description provided for @updateBannerTitle.
  ///
  /// In en, this message translates to:
  /// **'Orbit {version} is available'**
  String updateBannerTitle(String version);

  /// No description provided for @updateBannerDismissTooltip.
  ///
  /// In en, this message translates to:
  /// **'Dismiss update'**
  String get updateBannerDismissTooltip;

  /// No description provided for @transfersPillHint.
  ///
  /// In en, this message translates to:
  /// **'Opens Transfers'**
  String get transfersPillHint;

  /// No description provided for @transfersPillLabel.
  ///
  /// In en, this message translates to:
  /// **'Uploading {count, plural, =1{1 file} other{{count} files}} · {percent}%'**
  String transfersPillLabel(int count, int percent);

  /// No description provided for @settingsAppearanceSection.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearanceSection;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeFollowingPhone.
  ///
  /// In en, this message translates to:
  /// **'Following this phone. Choose Light or Dark to override.'**
  String get themeFollowingPhone;

  /// No description provided for @themeDarkOn.
  ///
  /// In en, this message translates to:
  /// **'Dark colors are on for Orbit.'**
  String get themeDarkOn;

  /// No description provided for @themeLightOn.
  ///
  /// In en, this message translates to:
  /// **'Light colors are on for Orbit.'**
  String get themeLightOn;

  /// No description provided for @themeSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the appearance.'**
  String get themeSaveFailed;

  /// No description provided for @settingsLanguageSection.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageSection;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @languageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageSpanish.
  ///
  /// In en, this message translates to:
  /// **'Español'**
  String get languageSpanish;

  /// No description provided for @languageHindi.
  ///
  /// In en, this message translates to:
  /// **'हिन्दी'**
  String get languageHindi;

  /// No description provided for @languageSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the language.'**
  String get languageSaveFailed;

  /// No description provided for @settingsSecuritySection.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSecuritySection;

  /// No description provided for @recoveryPhraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery phrase'**
  String get recoveryPhraseTitle;

  /// No description provided for @settingsRecoveryPhraseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show or copy the 24 words that restore this vault.'**
  String get settingsRecoveryPhraseSubtitle;

  /// No description provided for @settingsLocalIndexTitle.
  ///
  /// In en, this message translates to:
  /// **'Local index'**
  String get settingsLocalIndexTitle;

  /// No description provided for @settingsLocalIndexSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Names, sizes, and folders sit in an encrypted SQLCipher database on this phone. File contents stay sealed.'**
  String get settingsLocalIndexSubtitle;

  /// No description provided for @settingsBackupSection.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get settingsBackupSection;

  /// No description provided for @settingsBackupWifiTitle.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only'**
  String get settingsBackupWifiTitle;

  /// No description provided for @settingsBackupWifiSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Upload only while connected to Wi-Fi.'**
  String get settingsBackupWifiSubtitle;

  /// No description provided for @settingsBackupWifiSemantics.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi only uploads'**
  String get settingsBackupWifiSemantics;

  /// No description provided for @settingsBackupChargingTitle.
  ///
  /// In en, this message translates to:
  /// **'Charging only'**
  String get settingsBackupChargingTitle;

  /// No description provided for @settingsBackupChargingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Upload only while charging.'**
  String get settingsBackupChargingSubtitle;

  /// No description provided for @settingsBackupChargingSemantics.
  ///
  /// In en, this message translates to:
  /// **'Charging only uploads'**
  String get settingsBackupChargingSemantics;

  /// No description provided for @settingsBackupCameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera folder'**
  String get settingsBackupCameraTitle;

  /// No description provided for @settingsBackupCameraNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get settingsBackupCameraNotSet;

  /// No description provided for @settingsBackupCameraRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get settingsBackupCameraRemove;

  /// No description provided for @settingsDataSection.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get settingsDataSection;

  /// No description provided for @settingsTrashTitle.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get settingsTrashTitle;

  /// No description provided for @settingsTrashSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Restore items or delete them permanently.'**
  String get settingsTrashSubtitle;

  /// No description provided for @transfersTitle.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get transfersTitle;

  /// No description provided for @settingsTransfersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'See uploads, pause or cancel them, and check completed files.'**
  String get settingsTransfersSubtitle;

  /// No description provided for @settingsExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export decrypted'**
  String get settingsExportTitle;

  /// No description provided for @settingsExportSubtitleProgress.
  ///
  /// In en, this message translates to:
  /// **'Writing files to the folder you chose...'**
  String get settingsExportSubtitleProgress;

  /// No description provided for @settingsExportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Write every file as plaintext into a folder you pick.'**
  String get settingsExportSubtitle;

  /// No description provided for @settingsVaultSection.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get settingsVaultSection;

  /// No description provided for @settingsHealthTitle.
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get settingsHealthTitle;

  /// No description provided for @settingsHealthSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verify that stored parts still decrypt.'**
  String get settingsHealthSubtitle;

  /// No description provided for @settingsAboutSection.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAboutSection;

  /// No description provided for @settingsUpdatesTitle.
  ///
  /// In en, this message translates to:
  /// **'App updates'**
  String get settingsUpdatesTitle;

  /// No description provided for @settingsWhereFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Where files live'**
  String get settingsWhereFilesTitle;

  /// No description provided for @settingsWhereFilesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Local vaults stay on this phone. Signing in with Telegram during setup stores encrypted files in your own channel.'**
  String get settingsWhereFilesSubtitle;

  /// No description provided for @settingsDesignGalleryTitle.
  ///
  /// In en, this message translates to:
  /// **'Design gallery'**
  String get settingsDesignGalleryTitle;

  /// No description provided for @settingsDesignGallerySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Colour, type, buttons, chips, tiles, and states.'**
  String get settingsDesignGallerySubtitle;

  /// No description provided for @settingsSourceCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get settingsSourceCodeTitle;

  /// No description provided for @settingsMitTitle.
  ///
  /// In en, this message translates to:
  /// **'MIT license'**
  String get settingsMitTitle;

  /// No description provided for @settingsMitSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Orbit is released under the MIT license. The full text ships in the source repository.'**
  String get settingsMitSubtitle;

  /// No description provided for @settingsTelegramApiTitle.
  ///
  /// In en, this message translates to:
  /// **'Telegram API'**
  String get settingsTelegramApiTitle;

  /// No description provided for @settingsTelegramApiSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Telegram sign-in uses the Telegram API. Orbit is not affiliated with or endorsed by Telegram.'**
  String get settingsTelegramApiSubtitle;

  /// No description provided for @settingsSourceCopied.
  ///
  /// In en, this message translates to:
  /// **'Source link copied.'**
  String get settingsSourceCopied;

  /// No description provided for @folderPickerFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the folder picker.'**
  String get folderPickerFailed;

  /// No description provided for @exportFailedCount.
  ///
  /// In en, this message translates to:
  /// **'Exported {exported} files to {path}.'**
  String exportFailedCount(int exported, String path);

  /// No description provided for @exportFailedPartial.
  ///
  /// In en, this message translates to:
  /// **'Exported {exported} files. {failed} could not be written.'**
  String exportFailedPartial(int exported, int failed);

  /// No description provided for @exportVaultFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not export the vault.'**
  String get exportVaultFailed;

  /// No description provided for @cameraFolderSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the camera folder.'**
  String get cameraFolderSaveFailed;

  /// No description provided for @updateStatusCheck.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get updateStatusCheck;

  /// No description provided for @updateStatusChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking...'**
  String get updateStatusChecking;

  /// No description provided for @updateStatusUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the latest version'**
  String get updateStatusUpToDate;

  /// No description provided for @updateStatusAvailableGeneric.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get updateStatusAvailableGeneric;

  /// No description provided for @updateStatusAvailableVersion.
  ///
  /// In en, this message translates to:
  /// **'Update to {version} available'**
  String updateStatusAvailableVersion(String version);

  /// No description provided for @updateStatusDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading update...'**
  String get updateStatusDownloading;

  /// No description provided for @updateStatusDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Update downloaded'**
  String get updateStatusDownloaded;

  /// No description provided for @updateStatusAwaitingPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow app installs to continue'**
  String get updateStatusAwaitingPermission;

  /// No description provided for @updateStatusInstalling.
  ///
  /// In en, this message translates to:
  /// **'Opening installer...'**
  String get updateStatusInstalling;

  /// No description provided for @updateStatusError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check for updates. Tap to retry.'**
  String get updateStatusError;

  /// No description provided for @updateSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Orbit'**
  String get updateSheetTitle;

  /// No description provided for @updateWhatsNew.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get updateWhatsNew;

  /// No description provided for @updateVersionOnly.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String updateVersionOnly(String version);

  /// No description provided for @updateVersionFrom.
  ///
  /// In en, this message translates to:
  /// **'Version {current} → {version}'**
  String updateVersionFrom(String current, String version);

  /// No description provided for @updateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking for updates...'**
  String get updateChecking;

  /// No description provided for @updateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the latest version.'**
  String get updateUpToDate;

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check for updates.'**
  String get updateCheckFailed;

  /// No description provided for @updateCheckPrompt.
  ///
  /// In en, this message translates to:
  /// **'Check for the latest Orbit release.'**
  String get updateCheckPrompt;

  /// No description provided for @updateReadyToInstall.
  ///
  /// In en, this message translates to:
  /// **'The update is ready to install.'**
  String get updateReadyToInstall;

  /// No description provided for @updateInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get updateInstall;

  /// No description provided for @updatePermissionMessage.
  ///
  /// In en, this message translates to:
  /// **'Allow Orbit to install apps in the next screen, then return here. Installation continues automatically.'**
  String get updatePermissionMessage;

  /// No description provided for @updatePermissionSettings.
  ///
  /// In en, this message translates to:
  /// **'Open permission settings'**
  String get updatePermissionSettings;

  /// No description provided for @updateInstalling.
  ///
  /// In en, this message translates to:
  /// **'Opening the system installer...'**
  String get updateInstalling;

  /// No description provided for @updateErrorFallback.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update Orbit.'**
  String get updateErrorFallback;

  /// No description provided for @updateDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading... {received}'**
  String updateDownloading(String received);

  /// No description provided for @updateDownloadProgress.
  ///
  /// In en, this message translates to:
  /// **'{percent}% · {received} of {total}'**
  String updateDownloadProgress(int percent, String received, String total);

  /// No description provided for @recoveryNoKey.
  ///
  /// In en, this message translates to:
  /// **'No vault key is stored on this device.'**
  String get recoveryNoKey;

  /// No description provided for @recoveryReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the vault key. Try again.'**
  String get recoveryReadFailed;

  /// No description provided for @recoveryReading.
  ///
  /// In en, this message translates to:
  /// **'Reading...'**
  String get recoveryReading;

  /// No description provided for @recoveryShowButton.
  ///
  /// In en, this message translates to:
  /// **'Show recovery phrase'**
  String get recoveryShowButton;

  /// No description provided for @recoveryNeedWords.
  ///
  /// In en, this message translates to:
  /// **'You need these words to open the vault on another phone. Orbit cannot reset them for you.'**
  String get recoveryNeedWords;

  /// No description provided for @recoveryCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied recovery phrase'**
  String get recoveryCopied;

  /// No description provided for @recoveryCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy recovery phrase'**
  String get recoveryCopy;

  /// No description provided for @recoveryHide.
  ///
  /// In en, this message translates to:
  /// **'Hide recovery phrase'**
  String get recoveryHide;

  /// No description provided for @recoveryWarning.
  ///
  /// In en, this message translates to:
  /// **'Anyone with these 24 words can read your vault. Keep them private and never share them.'**
  String get recoveryWarning;

  /// No description provided for @onboardingCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create the vault. Try again.'**
  String get onboardingCreateFailed;

  /// No description provided for @onboardingPhraseReadFailed.
  ///
  /// In en, this message translates to:
  /// **'That phrase could not be read. Try again.'**
  String get onboardingPhraseReadFailed;

  /// No description provided for @onboardingSaveKeyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the vault key. Try again.'**
  String get onboardingSaveKeyFailed;

  /// No description provided for @restoreErrorWrongWordCount.
  ///
  /// In en, this message translates to:
  /// **'A recovery phrase has 24 words. Check the count and try again.'**
  String get restoreErrorWrongWordCount;

  /// No description provided for @restoreErrorUnknownWord.
  ///
  /// In en, this message translates to:
  /// **'One of those words is not in the recovery word list.'**
  String get restoreErrorUnknownWord;

  /// No description provided for @restoreErrorBadChecksum.
  ///
  /// In en, this message translates to:
  /// **'Those words do not form a valid recovery phrase.'**
  String get restoreErrorBadChecksum;

  /// No description provided for @welcomeTagline.
  ///
  /// In en, this message translates to:
  /// **'Your private files, encrypted on your phone.'**
  String get welcomeTagline;

  /// No description provided for @welcomeNoAccount.
  ///
  /// In en, this message translates to:
  /// **'No account. No server.'**
  String get welcomeNoAccount;

  /// No description provided for @welcomeCreateVault.
  ///
  /// In en, this message translates to:
  /// **'Create vault'**
  String get welcomeCreateVault;

  /// No description provided for @welcomeCreatingVault.
  ///
  /// In en, this message translates to:
  /// **'Creating vault...'**
  String get welcomeCreatingVault;

  /// No description provided for @welcomeRestoreVault.
  ///
  /// In en, this message translates to:
  /// **'Restore vault'**
  String get welcomeRestoreVault;

  /// No description provided for @welcomeTelegramSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Telegram'**
  String get welcomeTelegramSignIn;

  /// No description provided for @welcomeCreateVaultNote.
  ///
  /// In en, this message translates to:
  /// **'Create vault stores files on this phone. Sign in with Telegram to store them in your own channel. Your recovery phrase is always available in Settings.'**
  String get welcomeCreateVaultNote;

  /// No description provided for @restoreBackTooltip.
  ///
  /// In en, this message translates to:
  /// **'Back to welcome'**
  String get restoreBackTooltip;

  /// No description provided for @restoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore a vault'**
  String get restoreTitle;

  /// No description provided for @restoreSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the 24 word recovery phrase you saved when you created this vault.'**
  String get restoreSubtitle;

  /// No description provided for @restorePhraseHelper.
  ///
  /// In en, this message translates to:
  /// **'24 words, separated by spaces.'**
  String get restorePhraseHelper;

  /// No description provided for @restoringVault.
  ///
  /// In en, this message translates to:
  /// **'Restoring vault...'**
  String get restoringVault;

  /// No description provided for @restoreTelegramConnectedDetail.
  ///
  /// In en, this message translates to:
  /// **'Telegram account connected. Restore to open your vault.'**
  String get restoreTelegramConnectedDetail;

  /// No description provided for @restoreTelegramConnectDetail.
  ///
  /// In en, this message translates to:
  /// **'Saved in a Telegram channel? Connect the same account first, then enter your phrase.'**
  String get restoreTelegramConnectDetail;

  /// No description provided for @restoreTelegramConnected.
  ///
  /// In en, this message translates to:
  /// **'Telegram connected'**
  String get restoreTelegramConnected;

  /// No description provided for @restoreTelegramConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect Telegram account'**
  String get restoreTelegramConnect;

  /// No description provided for @telegramFilledFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Filled from clipboard.'**
  String get telegramFilledFromClipboard;

  /// No description provided for @telegramBrowserFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open a browser. Visit my.telegram.org/apps'**
  String get telegramBrowserFailed;

  /// No description provided for @telegramCouldNotContinue.
  ///
  /// In en, this message translates to:
  /// **'Telegram could not continue. Try again.'**
  String get telegramCouldNotContinue;

  /// No description provided for @telegramEnterApiId.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid API ID.'**
  String get telegramEnterApiId;

  /// No description provided for @telegramEnterApiHash.
  ///
  /// In en, this message translates to:
  /// **'Enter your API hash.'**
  String get telegramEnterApiHash;

  /// No description provided for @telegramMissingCredentials.
  ///
  /// In en, this message translates to:
  /// **'Telegram sign-in is missing its app credentials.'**
  String get telegramMissingCredentials;

  /// No description provided for @telegramSaveCredentialsFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save your Telegram credentials. Try again.'**
  String get telegramSaveCredentialsFailed;

  /// No description provided for @telegramEnterPhone.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number.'**
  String get telegramEnterPhone;

  /// No description provided for @telegramEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter the code Telegram sent.'**
  String get telegramEnterCode;

  /// No description provided for @telegramCodeResent.
  ///
  /// In en, this message translates to:
  /// **'Code sent again. Check Telegram.'**
  String get telegramCodeResent;

  /// No description provided for @telegramEnterPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get telegramEnterPassword;

  /// No description provided for @telegramOtherDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in another way'**
  String get telegramOtherDeviceTitle;

  /// No description provided for @telegramOtherDeviceMessage.
  ///
  /// In en, this message translates to:
  /// **'QR sign-in is not supported yet. Go back and sign in with a phone code.'**
  String get telegramOtherDeviceMessage;

  /// No description provided for @telegramRegistrationTitle.
  ///
  /// In en, this message translates to:
  /// **'Registration needed'**
  String get telegramRegistrationTitle;

  /// No description provided for @telegramRegistrationMessage.
  ///
  /// In en, this message translates to:
  /// **'Telegram asked you to register this number. This version cannot finish registration. Go back and try another number.'**
  String get telegramRegistrationMessage;

  /// No description provided for @telegramFinishingSignIn.
  ///
  /// In en, this message translates to:
  /// **'Finishing sign-in...'**
  String get telegramFinishingSignIn;

  /// No description provided for @telegramSignInEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'Telegram sign-in ended'**
  String get telegramSignInEndedTitle;

  /// No description provided for @telegramSignInEndedMessage.
  ///
  /// In en, this message translates to:
  /// **'This sign-in attempt ended. Go back and try again.'**
  String get telegramSignInEndedMessage;

  /// No description provided for @telegramConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting to Telegram...'**
  String get telegramConnecting;

  /// No description provided for @telegramCredentialsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Orbit uses the Telegram API to store an encrypted vault in a channel you own. Orbit is not affiliated with Telegram.'**
  String get telegramCredentialsSubtitle;

  /// No description provided for @telegramOpenApiPage.
  ///
  /// In en, this message translates to:
  /// **'Open my.telegram.org'**
  String get telegramOpenApiPage;

  /// No description provided for @telegramApiSteps.
  ///
  /// In en, this message translates to:
  /// **'1. Sign in in the browser.\n2. Open API development tools and create an app.\n3. Copy the API ID, then the API hash. Orbit fills the boxes when you return.'**
  String get telegramApiSteps;

  /// No description provided for @telegramApiIdLabel.
  ///
  /// In en, this message translates to:
  /// **'API ID'**
  String get telegramApiIdLabel;

  /// No description provided for @telegramApiHashLabel.
  ///
  /// In en, this message translates to:
  /// **'API Hash'**
  String get telegramApiHashLabel;

  /// No description provided for @telegramApiFreeNote.
  ///
  /// In en, this message translates to:
  /// **'Get these free at my.telegram.org for your own app'**
  String get telegramApiFreeNote;

  /// No description provided for @telegramContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get telegramContinue;

  /// No description provided for @telegramPhoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number'**
  String get telegramPhoneTitle;

  /// No description provided for @telegramPhoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Telegram sends a code to this number.'**
  String get telegramPhoneSubtitle;

  /// No description provided for @telegramPhoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get telegramPhoneLabel;

  /// No description provided for @telegramSendCode.
  ///
  /// In en, this message translates to:
  /// **'Send code'**
  String get telegramSendCode;

  /// No description provided for @telegramCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter the code'**
  String get telegramCodeTitle;

  /// No description provided for @telegramCodeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Type the code Telegram sent you.'**
  String get telegramCodeSubtitle;

  /// No description provided for @telegramCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get telegramCodeLabel;

  /// No description provided for @telegramResendCode.
  ///
  /// In en, this message translates to:
  /// **'Resend code'**
  String get telegramResendCode;

  /// No description provided for @telegramVerifyCode.
  ///
  /// In en, this message translates to:
  /// **'Verify code'**
  String get telegramVerifyCode;

  /// No description provided for @telegramPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get telegramPasswordTitle;

  /// No description provided for @telegramPasswordSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your account has a two-step password.'**
  String get telegramPasswordSubtitle;

  /// No description provided for @telegramPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Hint: {hint}'**
  String telegramPasswordHint(String hint);

  /// No description provided for @telegramPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get telegramPasswordLabel;

  /// No description provided for @telegramSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get telegramSignInButton;

  /// No description provided for @telegramConnectingButton.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get telegramConnectingButton;

  /// No description provided for @libraryImportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Import file'**
  String get libraryImportTooltip;

  /// No description provided for @libraryImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get libraryImport;

  /// No description provided for @libraryLoadMoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load more. Tap to retry.'**
  String get libraryLoadMoreFailed;

  /// No description provided for @libraryOptionsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Library options'**
  String get libraryOptionsTooltip;

  /// No description provided for @libraryNewFolder.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get libraryNewFolder;

  /// No description provided for @libraryRewindThisFolder.
  ///
  /// In en, this message translates to:
  /// **'Rewind this folder'**
  String get libraryRewindThisFolder;

  /// No description provided for @librarySearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get librarySearchTooltip;

  /// No description provided for @librarySearchPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Search files'**
  String get librarySearchPlaceholder;

  /// No description provided for @libraryEncryptedOnPhone.
  ///
  /// In en, this message translates to:
  /// **'Encrypted on this phone'**
  String get libraryEncryptedOnPhone;

  /// No description provided for @libraryEncryptedSemantics.
  ///
  /// In en, this message translates to:
  /// **'Encrypted on this phone, {files}, {folders}. Opens Health.'**
  String libraryEncryptedSemantics(String files, String folders);

  /// No description provided for @libraryCategorySemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}, {count}. Opens the {page} page.'**
  String libraryCategorySemantics(String label, String count, String page);

  /// No description provided for @libraryShowListTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show list'**
  String get libraryShowListTooltip;

  /// No description provided for @libraryShowGridTooltip.
  ///
  /// In en, this message translates to:
  /// **'Show grid'**
  String get libraryShowGridTooltip;

  /// No description provided for @libraryVaultOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the saved vault.'**
  String get libraryVaultOpenFailed;

  /// No description provided for @libraryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the library.'**
  String get libraryLoadFailed;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Tap Import to add files. They are encrypted on this phone before they are stored, so your folder stays private to this device.'**
  String get libraryEmptyBody;

  /// No description provided for @libraryMoreActionsTooltip.
  ///
  /// In en, this message translates to:
  /// **'More actions for {name}'**
  String libraryMoreActionsTooltip(String name);

  /// No description provided for @librarySaveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save a copy'**
  String get librarySaveCopy;

  /// No description provided for @libraryRenameNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get libraryRenameNameLabel;

  /// No description provided for @libraryRenamed.
  ///
  /// In en, this message translates to:
  /// **'Renamed.'**
  String get libraryRenamed;

  /// No description provided for @libraryRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not rename that item.'**
  String get libraryRenameFailed;

  /// No description provided for @librarySaveCopyDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Save a copy to'**
  String get librarySaveCopyDialogTitle;

  /// No description provided for @librarySaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}.'**
  String librarySaved(String name);

  /// No description provided for @librarySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save that file.'**
  String get librarySaveFailed;

  /// No description provided for @libraryFilePickerFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file picker.'**
  String get libraryFilePickerFailed;

  /// No description provided for @libraryCouldNotReadFile.
  ///
  /// In en, this message translates to:
  /// **'Could not read that file.'**
  String get libraryCouldNotReadFile;

  /// No description provided for @libraryAddedFiles.
  ///
  /// In en, this message translates to:
  /// **'Added {added} files to Transfers'**
  String libraryAddedFiles(int added);

  /// No description provided for @libraryAddedSomeFiles.
  ///
  /// In en, this message translates to:
  /// **'Added {added} of {total} files to Transfers'**
  String libraryAddedSomeFiles(int added, int total);

  /// No description provided for @libraryFolderNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get libraryFolderNameLabel;

  /// No description provided for @libraryFolderCreated.
  ///
  /// In en, this message translates to:
  /// **'Folder created.'**
  String get libraryFolderCreated;

  /// No description provided for @libraryFolderCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not create the folder.'**
  String get libraryFolderCreateFailed;

  /// No description provided for @movedToTrash.
  ///
  /// In en, this message translates to:
  /// **'Moved to Trash.'**
  String get movedToTrash;

  /// No description provided for @libraryDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete that item.'**
  String get libraryDeleteFailed;

  /// No description provided for @libraryRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored {name}.'**
  String libraryRestored(String name);

  /// No description provided for @libraryRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore that item.'**
  String get libraryRestoreFailed;

  /// No description provided for @detailsType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get detailsType;

  /// No description provided for @detailsSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get detailsSize;

  /// No description provided for @detailsLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get detailsLocation;

  /// No description provided for @detailsModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get detailsModified;

  /// No description provided for @detailsStored.
  ///
  /// In en, this message translates to:
  /// **'Stored'**
  String get detailsStored;

  /// No description provided for @detailsEncryptedBeforeStorage.
  ///
  /// In en, this message translates to:
  /// **'Encrypted before storage'**
  String get detailsEncryptedBeforeStorage;

  /// No description provided for @detailsFileType.
  ///
  /// In en, this message translates to:
  /// **'{type} file'**
  String detailsFileType(String type);

  /// No description provided for @categoryLoadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load files'**
  String get categoryLoadFailedTitle;

  /// No description provided for @categoryLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'The library could not be read on this phone. Try again.'**
  String get categoryLoadFailedBody;

  /// No description provided for @categoryBackToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Back to library'**
  String get categoryBackToLibrary;

  /// No description provided for @categoryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Files in this category show up here, newest first, across all your folders.'**
  String get categoryEmptyBody;

  /// No description provided for @categoryEmptyImages.
  ///
  /// In en, this message translates to:
  /// **'No images yet'**
  String get categoryEmptyImages;

  /// No description provided for @categoryEmptyVideos.
  ///
  /// In en, this message translates to:
  /// **'No videos yet'**
  String get categoryEmptyVideos;

  /// No description provided for @categoryEmptyAudio.
  ///
  /// In en, this message translates to:
  /// **'No audio yet'**
  String get categoryEmptyAudio;

  /// No description provided for @categoryEmptyDocuments.
  ///
  /// In en, this message translates to:
  /// **'No documents yet'**
  String get categoryEmptyDocuments;

  /// No description provided for @categoryEmptyOther.
  ///
  /// In en, this message translates to:
  /// **'No other files yet'**
  String get categoryEmptyOther;

  /// No description provided for @categoryEmptyAll.
  ///
  /// In en, this message translates to:
  /// **'No files yet'**
  String get categoryEmptyAll;

  /// No description provided for @categoryToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get categoryToday;

  /// No description provided for @categoryYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get categoryYesterday;

  /// No description provided for @recentEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get recentEarlier;

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days} days ago'**
  String daysAgo(int days);

  /// No description provided for @monthJan.
  ///
  /// In en, this message translates to:
  /// **'Jan'**
  String get monthJan;

  /// No description provided for @monthFeb.
  ///
  /// In en, this message translates to:
  /// **'Feb'**
  String get monthFeb;

  /// No description provided for @monthMar.
  ///
  /// In en, this message translates to:
  /// **'Mar'**
  String get monthMar;

  /// No description provided for @monthApr.
  ///
  /// In en, this message translates to:
  /// **'Apr'**
  String get monthApr;

  /// No description provided for @monthMay.
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get monthMay;

  /// No description provided for @monthJun.
  ///
  /// In en, this message translates to:
  /// **'Jun'**
  String get monthJun;

  /// No description provided for @monthJul.
  ///
  /// In en, this message translates to:
  /// **'Jul'**
  String get monthJul;

  /// No description provided for @monthAug.
  ///
  /// In en, this message translates to:
  /// **'Aug'**
  String get monthAug;

  /// No description provided for @monthSep.
  ///
  /// In en, this message translates to:
  /// **'Sep'**
  String get monthSep;

  /// No description provided for @monthOct.
  ///
  /// In en, this message translates to:
  /// **'Oct'**
  String get monthOct;

  /// No description provided for @monthNov.
  ///
  /// In en, this message translates to:
  /// **'Nov'**
  String get monthNov;

  /// No description provided for @monthDec.
  ///
  /// In en, this message translates to:
  /// **'Dec'**
  String get monthDec;

  /// No description provided for @recentLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load recent files.'**
  String get recentLoadFailed;

  /// No description provided for @recentEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No recent files'**
  String get recentEmptyTitle;

  /// No description provided for @recentEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Every file you import lands here, newest first, across all your folders.'**
  String get recentEmptyBody;

  /// No description provided for @recentBrowseLibrary.
  ///
  /// In en, this message translates to:
  /// **'Browse Library'**
  String get recentBrowseLibrary;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search names'**
  String get searchHint;

  /// No description provided for @searchClearTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get searchClearTooltip;

  /// No description provided for @searchEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Search your vault'**
  String get searchEmptyTitle;

  /// No description provided for @searchEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Type a name to search. Matching stays on this phone.'**
  String get searchEmptyBody;

  /// No description provided for @searchRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecent;

  /// No description provided for @searchFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not search.'**
  String get searchFailedTitle;

  /// No description provided for @searchFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Try again in a moment.'**
  String get searchFailedBody;

  /// No description provided for @searchNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'No matches.'**
  String get searchNoMatchesTitle;

  /// No description provided for @searchNoMatchesBody.
  ///
  /// In en, this message translates to:
  /// **'Try a shorter prefix or another name.'**
  String get searchNoMatchesBody;

  /// No description provided for @trashLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load Trash.'**
  String get trashLoadFailed;

  /// No description provided for @trashEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Trash is empty.'**
  String get trashEmptyTitle;

  /// No description provided for @trashEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Deleted files wait here until you restore or remove them permanently.'**
  String get trashEmptyBody;

  /// No description provided for @trashPurge.
  ///
  /// In en, this message translates to:
  /// **'Purge'**
  String get trashPurge;

  /// No description provided for @trashDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently?'**
  String get trashDeleteConfirmTitle;

  /// No description provided for @trashDeleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{name} and everything inside it will be removed. This cannot be undone.'**
  String trashDeleteConfirmBody(String name);

  /// No description provided for @trashDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted {name}.'**
  String trashDeleted(String name);

  /// No description provided for @trashPurgeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not purge that item.'**
  String get trashPurgeFailed;

  /// No description provided for @rewindTitle.
  ///
  /// In en, this message translates to:
  /// **'Rewind'**
  String get rewindTitle;

  /// No description provided for @rewindLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load history.'**
  String get rewindLoadFailed;

  /// No description provided for @rewindEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No history yet.'**
  String get rewindEmptyTitle;

  /// No description provided for @rewindEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Changes to this folder will appear here once you make them.'**
  String get rewindEmptyBody;

  /// No description provided for @rewindNothingAtTime.
  ///
  /// In en, this message translates to:
  /// **'Nothing in this folder at this time.'**
  String get rewindNothingAtTime;

  /// No description provided for @rewindRestoreName.
  ///
  /// In en, this message translates to:
  /// **'Restore name'**
  String get rewindRestoreName;

  /// No description provided for @rewindDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get rewindDeleted;

  /// No description provided for @rewindRenamedTo.
  ///
  /// In en, this message translates to:
  /// **'Renamed to {name}.'**
  String rewindRenamedTo(String name);

  /// No description provided for @rewindRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not rename that item.'**
  String get rewindRenameFailed;

  /// No description provided for @healthRepairNone.
  ///
  /// In en, this message translates to:
  /// **'No parts could be repaired. Parity may be missing or damaged.'**
  String get healthRepairNone;

  /// No description provided for @healthRepairedOne.
  ///
  /// In en, this message translates to:
  /// **'Repaired 1 part from parity.'**
  String get healthRepairedOne;

  /// No description provided for @healthRepairedMany.
  ///
  /// In en, this message translates to:
  /// **'Repaired {count} parts from parity.'**
  String healthRepairedMany(int count);

  /// No description provided for @healthRepairFailed.
  ///
  /// In en, this message translates to:
  /// **'Repair could not finish. Try again.'**
  String get healthRepairFailed;

  /// No description provided for @healthUnknownFile.
  ///
  /// In en, this message translates to:
  /// **'Unknown file'**
  String get healthUnknownFile;

  /// No description provided for @healthScanningButton.
  ///
  /// In en, this message translates to:
  /// **'Scanning...'**
  String get healthScanningButton;

  /// No description provided for @healthScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get healthScanAgain;

  /// No description provided for @healthPartsChecked.
  ///
  /// In en, this message translates to:
  /// **'Parts checked'**
  String get healthPartsChecked;

  /// No description provided for @healthMissing.
  ///
  /// In en, this message translates to:
  /// **'Missing'**
  String get healthMissing;

  /// No description provided for @healthUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Unreadable'**
  String get healthUnreadable;

  /// No description provided for @healthMissingStatus.
  ///
  /// In en, this message translates to:
  /// **'Missing'**
  String get healthMissingStatus;

  /// No description provided for @healthUnreadableStatus.
  ///
  /// In en, this message translates to:
  /// **'Unreadable'**
  String get healthUnreadableStatus;

  /// No description provided for @healthIssuesSection.
  ///
  /// In en, this message translates to:
  /// **'Issues'**
  String get healthIssuesSection;

  /// No description provided for @healthParityInfo.
  ///
  /// In en, this message translates to:
  /// **'Orbit stores parity for multi-part files. Repair rebuilds a missing part from surviving parts and parity. If parity is missing or too many parts are gone, Orbit says so and changes nothing.'**
  String get healthParityInfo;

  /// No description provided for @healthRepairing.
  ///
  /// In en, this message translates to:
  /// **'Repairing...'**
  String get healthRepairing;

  /// No description provided for @healthRepairButton.
  ///
  /// In en, this message translates to:
  /// **'Repair missing parts'**
  String get healthRepairButton;

  /// No description provided for @healthStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'The scan could not finish. Try again.'**
  String get healthStatusFailed;

  /// No description provided for @healthStatusChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking stored parts...'**
  String get healthStatusChecking;

  /// No description provided for @healthStatusNotChecked.
  ///
  /// In en, this message translates to:
  /// **'Not checked yet.'**
  String get healthStatusNotChecked;

  /// No description provided for @healthStatusNothingToCheck.
  ///
  /// In en, this message translates to:
  /// **'Nothing to check yet.'**
  String get healthStatusNothingToCheck;

  /// No description provided for @healthStatusAllIntact.
  ///
  /// In en, this message translates to:
  /// **'All checked parts are intact.'**
  String get healthStatusAllIntact;

  /// No description provided for @healthStatusOneNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'1 part needs attention.'**
  String get healthStatusOneNeedsAttention;

  /// No description provided for @healthStatusManyNeedAttention.
  ///
  /// In en, this message translates to:
  /// **'{count} parts need attention.'**
  String healthStatusManyNeedAttention(int count);

  /// No description provided for @healthLastCheckedReading.
  ///
  /// In en, this message translates to:
  /// **'Reading local ciphertext only.'**
  String get healthLastCheckedReading;

  /// No description provided for @healthLastCheckedImportThenScan.
  ///
  /// In en, this message translates to:
  /// **'Import a file, then scan again.'**
  String get healthLastCheckedImportThenScan;

  /// No description provided for @healthLastChecked.
  ///
  /// In en, this message translates to:
  /// **'Last checked {time}'**
  String healthLastChecked(String time);

  /// No description provided for @healthRingSemanticsNoParts.
  ///
  /// In en, this message translates to:
  /// **'Vault health, no parts checked'**
  String get healthRingSemanticsNoParts;

  /// No description provided for @healthRingSemanticsPercent.
  ///
  /// In en, this message translates to:
  /// **'Vault health, {percent} percent verified'**
  String healthRingSemanticsPercent(int percent);

  /// No description provided for @healthVerified.
  ///
  /// In en, this message translates to:
  /// **'verified'**
  String get healthVerified;

  /// No description provided for @healthPartStatus.
  ///
  /// In en, this message translates to:
  /// **'Part {number} · {status}'**
  String healthPartStatus(int number, String status);

  /// No description provided for @healthPartStatusWithDetail.
  ///
  /// In en, this message translates to:
  /// **'Part {number} · {status} · {detail}'**
  String healthPartStatusWithDetail(int number, String status, String detail);

  /// No description provided for @viewerOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this file.'**
  String get viewerOpenFailed;

  /// No description provided for @viewerOpeningFile.
  ///
  /// In en, this message translates to:
  /// **'Opening file'**
  String get viewerOpeningFile;

  /// No description provided for @viewerShowImageFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not show this image.'**
  String get viewerShowImageFailed;

  /// No description provided for @viewerReadFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read this file.'**
  String get viewerReadFileFailed;

  /// No description provided for @viewerReadingDocument.
  ///
  /// In en, this message translates to:
  /// **'Reading document'**
  String get viewerReadingDocument;

  /// No description provided for @viewerPreviousImage.
  ///
  /// In en, this message translates to:
  /// **'Previous image'**
  String get viewerPreviousImage;

  /// No description provided for @viewerNextImage.
  ///
  /// In en, this message translates to:
  /// **'Next image'**
  String get viewerNextImage;

  /// No description provided for @viewerDoubleTapZoom.
  ///
  /// In en, this message translates to:
  /// **'Double tap to zoom'**
  String get viewerDoubleTapZoom;

  /// No description provided for @viewerResetZoom.
  ///
  /// In en, this message translates to:
  /// **'Reset zoom'**
  String get viewerResetZoom;

  /// No description provided for @viewerPageIndicator.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String viewerPageIndicator(int current, int total);

  /// No description provided for @viewerPageSemantics.
  ///
  /// In en, this message translates to:
  /// **'Image {current} of {total}, {name}'**
  String viewerPageSemantics(int current, int total, String name);

  /// No description provided for @viewerDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete that file.'**
  String get viewerDeleteFailed;

  /// No description provided for @viewerRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore that file.'**
  String get viewerRestoreFailed;

  /// No description provided for @transfersActiveCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 active} other{{count} active}}'**
  String transfersActiveCount(int count);

  /// No description provided for @transfersLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load transfers.'**
  String get transfersLoadFailed;

  /// No description provided for @transfersEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing in transit'**
  String get transfersEmptyTitle;

  /// No description provided for @transfersEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Files you import appear here. Uploads run while Orbit is open and keep their place if you leave this screen.'**
  String get transfersEmptyBody;

  /// No description provided for @transfersBrowseLibrary.
  ///
  /// In en, this message translates to:
  /// **'Browse library'**
  String get transfersBrowseLibrary;

  /// No description provided for @transfersActionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'That action is not available right now.'**
  String get transfersActionUnavailable;

  /// No description provided for @transfersCompletedSection.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get transfersCompletedSection;

  /// No description provided for @transfersPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing'**
  String get transfersPreparing;

  /// No description provided for @transfersStateUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading'**
  String get transfersStateUploading;

  /// No description provided for @transfersStateWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get transfersStateWaiting;

  /// No description provided for @transfersStatePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get transfersStatePaused;

  /// No description provided for @transfersStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get transfersStateFailed;

  /// No description provided for @transfersStateComplete.
  ///
  /// In en, this message translates to:
  /// **'Complete'**
  String get transfersStateComplete;

  /// No description provided for @transfersStateCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get transfersStateCancelled;

  /// No description provided for @transfersEstimating.
  ///
  /// In en, this message translates to:
  /// **'Estimating'**
  String get transfersEstimating;

  /// No description provided for @transfersSpeedLeft.
  ///
  /// In en, this message translates to:
  /// **'{speed} · {eta} left'**
  String transfersSpeedLeft(String speed, String eta);

  /// No description provided for @transfersPartsProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} parts'**
  String transfersPartsProgress(int done, int total);

  /// No description provided for @transfersBytesProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String transfersBytesProgress(String done, String total);

  /// No description provided for @transfersPausing.
  ///
  /// In en, this message translates to:
  /// **'Pausing…'**
  String get transfersPausing;

  /// No description provided for @transfersResuming.
  ///
  /// In en, this message translates to:
  /// **'Resuming…'**
  String get transfersResuming;

  /// No description provided for @transfersCancelling.
  ///
  /// In en, this message translates to:
  /// **'Cancelling…'**
  String get transfersCancelling;

  /// No description provided for @transfersRetrying.
  ///
  /// In en, this message translates to:
  /// **'Retrying…'**
  String get transfersRetrying;

  /// No description provided for @transfersPrioritizing.
  ///
  /// In en, this message translates to:
  /// **'Prioritizing…'**
  String get transfersPrioritizing;

  /// No description provided for @transferPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get transferPause;

  /// No description provided for @transferResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get transferResume;

  /// No description provided for @transferPrioritize.
  ///
  /// In en, this message translates to:
  /// **'Prioritize'**
  String get transferPrioritize;

  /// No description provided for @transferCancelSemantics.
  ///
  /// In en, this message translates to:
  /// **'Cancel upload of {name}'**
  String transferCancelSemantics(String name);

  /// No description provided for @transferPauseSemantics.
  ///
  /// In en, this message translates to:
  /// **'Pause upload of {name}'**
  String transferPauseSemantics(String name);

  /// No description provided for @transferPrioritizeSemantics.
  ///
  /// In en, this message translates to:
  /// **'Prioritize upload of {name}'**
  String transferPrioritizeSemantics(String name);

  /// No description provided for @transferResumeSemantics.
  ///
  /// In en, this message translates to:
  /// **'Resume upload of {name}'**
  String transferResumeSemantics(String name);

  /// No description provided for @transferRetrySemantics.
  ///
  /// In en, this message translates to:
  /// **'Retry upload of {name}'**
  String transferRetrySemantics(String name);

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterImages.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get filterImages;

  /// No description provided for @filterVideos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get filterVideos;

  /// No description provided for @filterAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get filterAudio;

  /// No description provided for @filterDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get filterDocuments;

  /// No description provided for @filterOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get filterOther;

  /// No description provided for @settingsOcrTitle.
  ///
  /// In en, this message translates to:
  /// **'On-device OCR'**
  String get settingsOcrTitle;

  /// No description provided for @settingsOcrSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Recognize text in photos and PDFs on this phone. Text and tags stay in your encrypted database and nothing is sent to a server.'**
  String get settingsOcrSubtitle;

  /// No description provided for @settingsOcrSemantics.
  ///
  /// In en, this message translates to:
  /// **'On-device OCR'**
  String get settingsOcrSemantics;

  /// No description provided for @settingsOcrSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the OCR setting.'**
  String get settingsOcrSaveFailed;

  /// No description provided for @settingsResilienceSection.
  ///
  /// In en, this message translates to:
  /// **'Resilience'**
  String get settingsResilienceSection;

  /// No description provided for @settingsResilientTitle.
  ///
  /// In en, this message translates to:
  /// **'Resilient mode'**
  String get settingsResilientTitle;

  /// No description provided for @settingsResilientSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Stores encrypted parity shards in a second private Telegram channel so missing parts can be rebuilt. Available for Telegram-backed vaults. Reopen the vault to apply.'**
  String get settingsResilientSubtitle;

  /// No description provided for @settingsResilientSemantics.
  ///
  /// In en, this message translates to:
  /// **'Resilient mode'**
  String get settingsResilientSemantics;

  /// No description provided for @settingsResilientSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the Resilient mode setting.'**
  String get settingsResilientSaveFailed;

  /// No description provided for @viewerOcrTooltip.
  ///
  /// In en, this message translates to:
  /// **'Recognize text'**
  String get viewerOcrTooltip;

  /// No description provided for @ocrSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'On-device OCR'**
  String get ocrSheetTitle;

  /// No description provided for @ocrNotice.
  ///
  /// In en, this message translates to:
  /// **'Runs on this phone. Recognized text and tags stay in your encrypted vault database.'**
  String get ocrNotice;

  /// No description provided for @ocrScanning.
  ///
  /// In en, this message translates to:
  /// **'Reading text on this device...'**
  String get ocrScanning;

  /// No description provided for @ocrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'On-device OCR is not available on this device.'**
  String get ocrUnavailable;

  /// No description provided for @ocrFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read text from this file.'**
  String get ocrFailed;

  /// No description provided for @ocrEmpty.
  ///
  /// In en, this message translates to:
  /// **'No text found in this file.'**
  String get ocrEmpty;

  /// No description provided for @ocrBusy.
  ///
  /// In en, this message translates to:
  /// **'OCR is already running.'**
  String get ocrBusy;

  /// No description provided for @ocrRecognizedText.
  ///
  /// In en, this message translates to:
  /// **'Recognized text'**
  String get ocrRecognizedText;

  /// No description provided for @ocrTagsLabel.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get ocrTagsLabel;

  /// No description provided for @ocrTagFieldHint.
  ///
  /// In en, this message translates to:
  /// **'Add a tag'**
  String get ocrTagFieldHint;

  /// No description provided for @ocrTagAddTooltip.
  ///
  /// In en, this message translates to:
  /// **'Add tag'**
  String get ocrTagAddTooltip;

  /// No description provided for @ocrRemoveTagSemantics.
  ///
  /// In en, this message translates to:
  /// **'Remove tag {tag}'**
  String ocrRemoveTagSemantics(String tag);

  /// No description provided for @ocrScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get ocrScanAgain;

  /// No description provided for @ocrSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save tags on this phone.'**
  String get ocrSaveFailed;

  /// No description provided for @ocrSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get ocrSave;

  /// No description provided for @ocrSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved on this phone.'**
  String get ocrSaved;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'es', 'hi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {


  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en': return AppLocalizationsEn();
    case 'es': return AppLocalizationsEs();
    case 'hi': return AppLocalizationsHi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.'
  );
}
