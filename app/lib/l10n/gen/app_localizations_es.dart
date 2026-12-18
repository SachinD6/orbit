import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get actionRetry => 'Reintentar';

  @override
  String get actionCancel => 'Cancelar';

  @override
  String get actionBack => 'Atrás';

  @override
  String get actionDelete => 'Eliminar';

  @override
  String get actionRestore => 'Restaurar';

  @override
  String get actionView => 'Ver';

  @override
  String get actionUndo => 'Deshacer';

  @override
  String get actionCreate => 'Crear';

  @override
  String get actionRename => 'Cambiar nombre';

  @override
  String get actionDetails => 'Detalles';

  @override
  String get actionUpdate => 'Actualizar';

  @override
  String get actionTryAgain => 'Inténtalo de nuevo';

  @override
  String get actionOk => 'OK';

  @override
  String get actionStartOver => 'Empezar de nuevo';

  @override
  String get actionClose => 'Cerrar';

  @override
  String get commonFolder => 'Carpeta';

  @override
  String get commonFile => 'Archivo';

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count elementos',
      one: '1 elemento',
    );
    return '$_temp0';
  }

  @override
  String filesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count archivos',
      one: '1 archivo',
    );
    return '$_temp0';
  }

  @override
  String foldersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count carpetas',
      one: '1 carpeta',
    );
    return '$_temp0';
  }

  @override
  String get bootstrapOpeningSemantics => 'Abriendo tu bóveda';

  @override
  String get bootstrapUnlocking => 'Desbloqueando tu bóveda';

  @override
  String get storageOpenFailureTitle => 'Orbit no pudo abrir el almacenamiento de la app';

  @override
  String get storageOpenFailureBody => 'Libera un poco de espacio o reinicia la aplicación y vuelve a intentarlo.';

  @override
  String get shareAddFailed => 'No se pudo añadir ese archivo.';

  @override
  String get addedToTransfers => 'Añadido a Transferencias';

  @override
  String get bootstrapFailureTitle => 'Orbit no pudo abrir tu bóveda';

  @override
  String get bootstrapRetrySemantics => 'Reintentar abrir la bóveda';

  @override
  String get bootstrapStartOverSemantics => 'Empezar de nuevo y quitar el acceso local';

  @override
  String get bootstrapStartOverRemoveSemantics => 'Quitar el acceso local y empezar de nuevo';

  @override
  String get startOverTitle => '¿Empezar de nuevo?';

  @override
  String get startOverDetailNoSession => 'Esto elimina la clave guardada y los datos de la sesión de Telegram en este dispositivo. Los archivos de la bóveda permanecen hasta que restaures una frase o borres el almacenamiento de la app.';

  @override
  String get startOverDetailWithSession => 'Esto borra los datos locales de esta bóveda, la clave guardada y los datos de la sesión de Telegram en este dispositivo. Puedes restaurarla más tarde con tu frase de recuperación.';

  @override
  String get bootstrapFailureKeyRead => 'No se pudo leer la clave guardada de la bóveda.';

  @override
  String get bootstrapFailureVaultRead => 'No se pudieron leer los archivos de la bóveda. Inténtalo de nuevo.';

  @override
  String get bootstrapFailureTelegramNotReady => 'Telegram no está listo. Inténtalo de nuevo.';

  @override
  String get bootstrapFailureGeneric => 'Algo salió mal al abrir la bóveda.';

  @override
  String get bootstrapFailureVaultFolderMissing => 'No se encontró la carpeta local de la bóveda.';

  @override
  String get bootstrapFailureResetFailed => 'No se pudo restablecer la bóveda local.';

  @override
  String get tabLibrary => 'Biblioteca';

  @override
  String get tabRecent => 'Recientes';

  @override
  String get tabSettings => 'Ajustes';

  @override
  String updateBannerTitle(String version) {
    return 'Orbit $version ya está disponible';
  }

  @override
  String get updateBannerDismissTooltip => 'Descartar actualización';

  @override
  String get transfersPillHint => 'Abre Transferencias';

  @override
  String transfersPillLabel(int count, int percent) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count archivos',
      one: '1 archivo',
    );
    return 'Subiendo $_temp0 · $percent%';
  }

  @override
  String get settingsAppearanceSection => 'Apariencia';

  @override
  String get themeSystem => 'Sistema';

  @override
  String get themeLight => 'Claro';

  @override
  String get themeDark => 'Oscuro';

  @override
  String get themeFollowingPhone => 'Sigue a este teléfono. Elige Claro u Oscuro para cambiarlo.';

  @override
  String get themeDarkOn => 'Los colores oscuros están activados en Orbit.';

  @override
  String get themeLightOn => 'Los colores claros están activados en Orbit.';

  @override
  String get themeSaveFailed => 'No se pudo guardar la apariencia.';

  @override
  String get settingsLanguageSection => 'Idioma';

  @override
  String get languageSystem => 'Sistema';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSpanish => 'Español';

  @override
  String get languageHindi => 'हिन्दी';

  @override
  String get languageSaveFailed => 'No se pudo guardar el idioma.';

  @override
  String get settingsSecuritySection => 'Seguridad';

  @override
  String get recoveryPhraseTitle => 'Frase de recuperación';

  @override
  String get settingsRecoveryPhraseSubtitle => 'Muestra o copia las 24 palabras que restauran esta bóveda.';

  @override
  String get settingsLocalIndexTitle => 'Índice local';

  @override
  String get settingsLocalIndexSubtitle => 'Los nombres, tamaños y carpetas están en una base de datos SQLCipher cifrada en este teléfono. El contenido de los archivos permanece sellado.';

  @override
  String get settingsBackupSection => 'Copia de seguridad';

  @override
  String get settingsBackupWifiTitle => 'Solo Wi-Fi';

  @override
  String get settingsBackupWifiSubtitle => 'Subir solo con conexión Wi-Fi.';

  @override
  String get settingsBackupWifiSemantics => 'Subidas solo por Wi-Fi';

  @override
  String get settingsBackupChargingTitle => 'Solo cargando';

  @override
  String get settingsBackupChargingSubtitle => 'Subir solo mientras se carga.';

  @override
  String get settingsBackupChargingSemantics => 'Subidas solo al cargar';

  @override
  String get settingsBackupCameraTitle => 'Carpeta de cámara';

  @override
  String get settingsBackupCameraNotSet => 'No configurada';

  @override
  String get settingsBackupCameraRemove => 'Quitar';

  @override
  String get settingsDataSection => 'Datos';

  @override
  String get settingsTrashTitle => 'Papelera';

  @override
  String get settingsTrashSubtitle => 'Restaura elementos o elimínalos de forma permanente.';

  @override
  String get transfersTitle => 'Transferencias';

  @override
  String get settingsTransfersSubtitle => 'Consulta las subidas, pausa o cancélalas y revisa los archivos completados.';

  @override
  String get settingsExportTitle => 'Exportar descifrado';

  @override
  String get settingsExportSubtitleProgress => 'Escribiendo archivos en la carpeta que elegiste...';

  @override
  String get settingsExportSubtitle => 'Escribe cada archivo como texto sin cifrar en una carpeta que elijas.';

  @override
  String get settingsVaultSection => 'Bóveda';

  @override
  String get settingsHealthTitle => 'Salud';

  @override
  String get settingsHealthSubtitle => 'Verifica que las partes almacenadas aún se descifren.';

  @override
  String get settingsAboutSection => 'Acerca de';

  @override
  String get settingsUpdatesTitle => 'Actualizaciones de la app';

  @override
  String get settingsWhereFilesTitle => 'Dónde viven los archivos';

  @override
  String get settingsWhereFilesSubtitle => 'Las bóvedas locales se quedan en este teléfono. Al iniciar sesión con Telegram durante la configuración, los archivos cifrados se guardan en tu propio canal.';

  @override
  String get settingsDesignGalleryTitle => 'Galería de diseño';

  @override
  String get settingsDesignGallerySubtitle => 'Color, tipografía, botones, chips, tarjetas y estados.';

  @override
  String get settingsSourceCodeTitle => 'Código fuente';

  @override
  String get settingsMitTitle => 'Licencia MIT';

  @override
  String get settingsMitSubtitle => 'Orbit se publica bajo la licencia MIT. El texto completo está en el repositorio de código fuente.';

  @override
  String get settingsTelegramApiTitle => 'API de Telegram';

  @override
  String get settingsTelegramApiSubtitle => 'El inicio de sesión con Telegram usa la API de Telegram. Orbit no está afiliado a Telegram ni cuenta con su respaldo.';

  @override
  String get settingsSourceCopied => 'Enlace del código fuente copiado.';

  @override
  String get folderPickerFailed => 'No se pudo abrir el selector de carpetas.';

  @override
  String exportFailedCount(int exported, String path) {
    return 'Se exportaron $exported archivos a $path.';
  }

  @override
  String exportFailedPartial(int exported, int failed) {
    return 'Se exportaron $exported archivos. No se pudieron escribir $failed.';
  }

  @override
  String get exportVaultFailed => 'No se pudo exportar la bóveda.';

  @override
  String get cameraFolderSaveFailed => 'No se pudo guardar la carpeta de cámara.';

  @override
  String get updateStatusCheck => 'Buscar actualizaciones';

  @override
  String get updateStatusChecking => 'Comprobando...';

  @override
  String get updateStatusUpToDate => 'Tienes la última versión';

  @override
  String get updateStatusAvailableGeneric => 'Actualización disponible';

  @override
  String updateStatusAvailableVersion(String version) {
    return 'Actualización a $version disponible';
  }

  @override
  String get updateStatusDownloading => 'Descargando actualización...';

  @override
  String get updateStatusDownloaded => 'Actualización descargada';

  @override
  String get updateStatusAwaitingPermission => 'Permite instalar apps para continuar';

  @override
  String get updateStatusInstalling => 'Abriendo el instalador...';

  @override
  String get updateStatusError => 'No se pudieron buscar actualizaciones. Toca para reintentar.';

  @override
  String get updateSheetTitle => 'Actualizar Orbit';

  @override
  String get updateWhatsNew => 'Novedades';

  @override
  String updateVersionOnly(String version) {
    return 'Versión $version';
  }

  @override
  String updateVersionFrom(String current, String version) {
    return 'Versión $current → $version';
  }

  @override
  String get updateChecking => 'Buscando actualizaciones...';

  @override
  String get updateUpToDate => 'Tienes la última versión.';

  @override
  String get updateCheckFailed => 'No se pudieron buscar actualizaciones.';

  @override
  String get updateCheckPrompt => 'Busca la última versión de Orbit.';

  @override
  String get updateReadyToInstall => 'La actualización está lista para instalarse.';

  @override
  String get updateInstall => 'Instalar';

  @override
  String get updatePermissionMessage => 'Permite que Orbit instale apps en la siguiente pantalla y luego vuelve aquí. La instalación continúa automáticamente.';

  @override
  String get updatePermissionSettings => 'Abrir ajustes de permisos';

  @override
  String get updateInstalling => 'Abriendo el instalador del sistema...';

  @override
  String get updateErrorFallback => 'No se pudo actualizar Orbit.';

  @override
  String updateDownloading(String received) {
    return 'Descargando... $received';
  }

  @override
  String updateDownloadProgress(int percent, String received, String total) {
    return '$percent% · $received de $total';
  }

  @override
  String get recoveryNoKey => 'No hay ninguna clave de bóveda guardada en este dispositivo.';

  @override
  String get recoveryReadFailed => 'No se pudo leer la clave de la bóveda. Inténtalo de nuevo.';

  @override
  String get recoveryReading => 'Leyendo...';

  @override
  String get recoveryShowButton => 'Mostrar frase de recuperación';

  @override
  String get recoveryNeedWords => 'Necesitas estas palabras para abrir la bóveda en otro teléfono. Orbit no puede restablecerlas por ti.';

  @override
  String get recoveryCopied => 'Frase de recuperación copiada';

  @override
  String get recoveryCopy => 'Copiar frase de recuperación';

  @override
  String get recoveryHide => 'Ocultar frase de recuperación';

  @override
  String get recoveryWarning => 'Cualquiera que tenga estas 24 palabras puede leer tu bóveda. Mantenlas en privado y nunca las compartas.';

  @override
  String get onboardingCreateFailed => 'No se pudo crear la bóveda. Inténtalo de nuevo.';

  @override
  String get onboardingPhraseReadFailed => 'No se pudo leer esa frase. Inténtalo de nuevo.';

  @override
  String get onboardingSaveKeyFailed => 'No se pudo guardar la clave de la bóveda. Inténtalo de nuevo.';

  @override
  String get restoreErrorWrongWordCount => 'Una frase de recuperación tiene 24 palabras. Comprueba la cantidad e inténtalo de nuevo.';

  @override
  String get restoreErrorUnknownWord => 'Una de esas palabras no está en la lista de palabras de recuperación.';

  @override
  String get restoreErrorBadChecksum => 'Esas palabras no forman una frase de recuperación válida.';

  @override
  String get welcomeTagline => 'Tus archivos privados, cifrados en tu teléfono.';

  @override
  String get welcomeNoAccount => 'Sin cuenta. Sin servidor.';

  @override
  String get welcomeCreateVault => 'Crear bóveda';

  @override
  String get welcomeCreatingVault => 'Creando bóveda...';

  @override
  String get welcomeRestoreVault => 'Restaurar bóveda';

  @override
  String get welcomeTelegramSignIn => 'Iniciar sesión con Telegram';

  @override
  String get welcomeCreateVaultNote => 'Crear bóveda guarda los archivos en este teléfono. Inicia sesión con Telegram para guardarlos en tu propio canal. Tu frase de recuperación siempre está disponible en Ajustes.';

  @override
  String get restoreBackTooltip => 'Volver a la bienvenida';

  @override
  String get restoreTitle => 'Restaurar una bóveda';

  @override
  String get restoreSubtitle => 'Introduce la frase de recuperación de 24 palabras que guardaste al crear esta bóveda.';

  @override
  String get restorePhraseHelper => '24 palabras separadas por espacios.';

  @override
  String get restoringVault => 'Restaurando bóveda...';

  @override
  String get restoreTelegramConnectedDetail => 'Cuenta de Telegram conectada. Restaura para abrir tu bóveda.';

  @override
  String get restoreTelegramConnectDetail => '¿Guardado en un canal de Telegram? Conecta primero la misma cuenta y luego introduce tu frase.';

  @override
  String get restoreTelegramConnected => 'Telegram conectado';

  @override
  String get restoreTelegramConnect => 'Conectar cuenta de Telegram';

  @override
  String get telegramFilledFromClipboard => 'Rellenado desde el portapapeles.';

  @override
  String get telegramBrowserFailed => 'No se pudo abrir un navegador. Visita my.telegram.org/apps';

  @override
  String get telegramCouldNotContinue => 'Telegram no pudo continuar. Inténtalo de nuevo.';

  @override
  String get telegramEnterApiId => 'Introduce un ID de API válido.';

  @override
  String get telegramEnterApiHash => 'Introduce tu hash de API.';

  @override
  String get telegramMissingCredentials => 'Al inicio de sesión con Telegram le faltan las credenciales de la app.';

  @override
  String get telegramSaveCredentialsFailed => 'No se pudieron guardar tus credenciales de Telegram. Inténtalo de nuevo.';

  @override
  String get telegramEnterPhone => 'Introduce tu número de teléfono.';

  @override
  String get telegramEnterCode => 'Introduce el código que envió Telegram.';

  @override
  String get telegramCodeResent => 'Código enviado de nuevo. Revisa Telegram.';

  @override
  String get telegramEnterPassword => 'Introduce tu contraseña.';

  @override
  String get telegramOtherDeviceTitle => 'Iniciar sesión de otra manera';

  @override
  String get telegramOtherDeviceMessage => 'El inicio de sesión por QR aún no es compatible. Vuelve e inicia sesión con un código por teléfono.';

  @override
  String get telegramRegistrationTitle => 'Se necesita registro';

  @override
  String get telegramRegistrationMessage => 'Telegram te pidió registrar este número. Esta versión no puede completar el registro. Vuelve e intenta con otro número.';

  @override
  String get telegramFinishingSignIn => 'Finalizando el inicio de sesión...';

  @override
  String get telegramSignInEndedTitle => 'El inicio de sesión con Telegram terminó';

  @override
  String get telegramSignInEndedMessage => 'Este intento de inicio de sesión terminó. Vuelve e inténtalo de nuevo.';

  @override
  String get telegramConnecting => 'Conectando con Telegram...';

  @override
  String get telegramCredentialsSubtitle => 'Orbit usa la API de Telegram para guardar una bóveda cifrada en un canal que te pertenece. Orbit no está afiliado a Telegram.';

  @override
  String get telegramOpenApiPage => 'Abrir my.telegram.org';

  @override
  String get telegramApiSteps => '1. Inicia sesión en el navegador.\n2. Abre Herramientas de desarrollo de API y crea una app.\n3. Copia el ID de API y luego el hash de API. Orbit rellena las casillas cuando regreses.';

  @override
  String get telegramApiIdLabel => 'ID de API';

  @override
  String get telegramApiHashLabel => 'Hash de API';

  @override
  String get telegramApiFreeNote => 'Consíguelos gratis en my.telegram.org para tu propia app';

  @override
  String get telegramContinue => 'Continuar';

  @override
  String get telegramPhoneTitle => 'Introduce tu número de teléfono';

  @override
  String get telegramPhoneSubtitle => 'Telegram envía un código a este número.';

  @override
  String get telegramPhoneLabel => 'Número de teléfono';

  @override
  String get telegramSendCode => 'Enviar código';

  @override
  String get telegramCodeTitle => 'Introduce el código';

  @override
  String get telegramCodeSubtitle => 'Escribe el código que te envió Telegram.';

  @override
  String get telegramCodeLabel => 'Código';

  @override
  String get telegramResendCode => 'Reenviar código';

  @override
  String get telegramVerifyCode => 'Verificar código';

  @override
  String get telegramPasswordTitle => 'Introduce tu contraseña';

  @override
  String get telegramPasswordSubtitle => 'Tu cuenta tiene una contraseña de dos pasos.';

  @override
  String telegramPasswordHint(String hint) {
    return 'Pista: $hint';
  }

  @override
  String get telegramPasswordLabel => 'Contraseña';

  @override
  String get telegramSignInButton => 'Iniciar sesión';

  @override
  String get telegramConnectingButton => 'Conectando...';

  @override
  String get libraryImportTooltip => 'Importar archivo';

  @override
  String get libraryImport => 'Importar';

  @override
  String get libraryLoadMoreFailed => 'No se pudo cargar más. Toca para reintentar.';

  @override
  String get libraryOptionsTooltip => 'Opciones de la biblioteca';

  @override
  String get libraryNewFolder => 'Nueva carpeta';

  @override
  String get libraryRewindThisFolder => 'Rebobinar esta carpeta';

  @override
  String get librarySearchTooltip => 'Buscar';

  @override
  String get librarySearchPlaceholder => 'Buscar archivos';

  @override
  String get libraryEncryptedOnPhone => 'Cifrado en este teléfono';

  @override
  String libraryEncryptedSemantics(String files, String folders) {
    return 'Cifrado en este teléfono, $files, $folders. Abre Salud.';
  }

  @override
  String libraryCategorySemantics(String label, String count, String page) {
    return '$label, $count. Abre la página $page.';
  }

  @override
  String get libraryShowListTooltip => 'Mostrar lista';

  @override
  String get libraryShowGridTooltip => 'Mostrar cuadrícula';

  @override
  String get libraryVaultOpenFailed => 'No se pudo abrir la bóveda guardada.';

  @override
  String get libraryLoadFailed => 'No se pudo cargar la biblioteca.';

  @override
  String get libraryEmptyTitle => 'Aquí aún no hay nada';

  @override
  String get libraryEmptyBody => 'Toca Importar para añadir archivos. Se cifran en este teléfono antes de guardarse, así que tu carpeta sigue siendo privada en este dispositivo.';

  @override
  String libraryMoreActionsTooltip(String name) {
    return 'Más acciones para $name';
  }

  @override
  String get librarySaveCopy => 'Guardar una copia';

  @override
  String get libraryRenameNameLabel => 'Nombre';

  @override
  String get libraryRenamed => 'Se cambió el nombre.';

  @override
  String get libraryRenameFailed => 'No se pudo cambiar el nombre de ese elemento.';

  @override
  String get librarySaveCopyDialogTitle => 'Guardar una copia en';

  @override
  String librarySaved(String name) {
    return 'Se guardó $name.';
  }

  @override
  String get librarySaveFailed => 'No se pudo guardar ese archivo.';

  @override
  String get libraryFilePickerFailed => 'No se pudo abrir el selector de archivos.';

  @override
  String get libraryCouldNotReadFile => 'No se pudo leer ese archivo.';

  @override
  String libraryAddedFiles(int added) {
    return 'Se añadieron $added archivos a Transferencias';
  }

  @override
  String libraryAddedSomeFiles(int added, int total) {
    return 'Se añadieron $added de $total archivos a Transferencias';
  }

  @override
  String get libraryFolderNameLabel => 'Nombre de la carpeta';

  @override
  String get libraryFolderCreated => 'Carpeta creada.';

  @override
  String get libraryFolderCreateFailed => 'No se pudo crear la carpeta.';

  @override
  String get movedToTrash => 'Se movió a la Papelera.';

  @override
  String get libraryDeleteFailed => 'No se pudo eliminar ese elemento.';

  @override
  String libraryRestored(String name) {
    return 'Se restauró $name.';
  }

  @override
  String get libraryRestoreFailed => 'No se pudo restaurar ese elemento.';

  @override
  String get detailsType => 'Tipo';

  @override
  String get detailsSize => 'Tamaño';

  @override
  String get detailsLocation => 'Ubicación';

  @override
  String get detailsModified => 'Modificado';

  @override
  String get detailsStored => 'Guardado';

  @override
  String get detailsEncryptedBeforeStorage => 'Cifrado antes de guardarse';

  @override
  String detailsFileType(String type) {
    return 'Archivo $type';
  }

  @override
  String get categoryLoadFailedTitle => 'No se pudieron cargar los archivos';

  @override
  String get categoryLoadFailedBody => 'No se pudo leer la biblioteca en este teléfono. Inténtalo de nuevo.';

  @override
  String get categoryBackToLibrary => 'Volver a la biblioteca';

  @override
  String get categoryEmptyBody => 'Los archivos de esta categoría aparecen aquí, del más reciente al más antiguo, en todas tus carpetas.';

  @override
  String get categoryEmptyImages => 'Aún no hay imágenes';

  @override
  String get categoryEmptyVideos => 'Aún no hay videos';

  @override
  String get categoryEmptyAudio => 'Aún no hay audio';

  @override
  String get categoryEmptyDocuments => 'Aún no hay documentos';

  @override
  String get categoryEmptyOther => 'Aún no hay otros archivos';

  @override
  String get categoryEmptyAll => 'Aún no hay archivos';

  @override
  String get categoryToday => 'Hoy';

  @override
  String get categoryYesterday => 'Ayer';

  @override
  String get recentEarlier => 'Antes';

  @override
  String daysAgo(int days) {
    return 'Hace $days días';
  }

  @override
  String get monthJan => 'ene';

  @override
  String get monthFeb => 'feb';

  @override
  String get monthMar => 'mar';

  @override
  String get monthApr => 'abr';

  @override
  String get monthMay => 'may';

  @override
  String get monthJun => 'jun';

  @override
  String get monthJul => 'jul';

  @override
  String get monthAug => 'ago';

  @override
  String get monthSep => 'sep';

  @override
  String get monthOct => 'oct';

  @override
  String get monthNov => 'nov';

  @override
  String get monthDec => 'dic';

  @override
  String get recentLoadFailed => 'No se pudieron cargar los archivos recientes.';

  @override
  String get recentEmptyTitle => 'No hay archivos recientes';

  @override
  String get recentEmptyBody => 'Cada archivo que importas aparece aquí, del más reciente al más antiguo, en todas tus carpetas.';

  @override
  String get recentBrowseLibrary => 'Explorar biblioteca';

  @override
  String get searchHint => 'Buscar nombres';

  @override
  String get searchClearTooltip => 'Borrar búsqueda';

  @override
  String get searchEmptyTitle => 'Busca en tu bóveda';

  @override
  String get searchEmptyBody => 'Escribe un nombre para buscar. La búsqueda se queda en este teléfono.';

  @override
  String get searchRecent => 'Búsquedas recientes';

  @override
  String get searchFailedTitle => 'No se pudo buscar.';

  @override
  String get searchFailedBody => 'Inténtalo de nuevo en un momento.';

  @override
  String get searchNoMatchesTitle => 'Sin coincidencias.';

  @override
  String get searchNoMatchesBody => 'Prueba con un prefijo más corto u otro nombre.';

  @override
  String get trashLoadFailed => 'No se pudo cargar la Papelera.';

  @override
  String get trashEmptyTitle => 'La papelera está vacía.';

  @override
  String get trashEmptyBody => 'Los archivos eliminados esperan aquí hasta que los restaures o los elimines de forma permanente.';

  @override
  String get trashPurge => 'Eliminar permanentemente';

  @override
  String get trashDeleteConfirmTitle => '¿Eliminar de forma permanente?';

  @override
  String trashDeleteConfirmBody(String name) {
    return 'Se eliminará $name y todo lo que contiene. Esta acción no se puede deshacer.';
  }

  @override
  String trashDeleted(String name) {
    return 'Se eliminó $name.';
  }

  @override
  String get trashPurgeFailed => 'No se pudo eliminar permanentemente ese elemento.';

  @override
  String get rewindTitle => 'Rebobinar';

  @override
  String get rewindLoadFailed => 'No se pudo cargar el historial.';

  @override
  String get rewindEmptyTitle => 'Aún no hay historial.';

  @override
  String get rewindEmptyBody => 'Los cambios de esta carpeta aparecerán aquí cuando los hagas.';

  @override
  String get rewindNothingAtTime => 'No había nada en esta carpeta en este momento.';

  @override
  String get rewindRestoreName => 'Restaurar nombre';

  @override
  String get rewindDeleted => 'Eliminado';

  @override
  String rewindRenamedTo(String name) {
    return 'Se cambió el nombre a $name.';
  }

  @override
  String get rewindRenameFailed => 'No se pudo cambiar el nombre de ese elemento.';

  @override
  String get healthRepairNone => 'No se pudo reparar ninguna parte. Es posible que falte la paridad o que esté dañada.';

  @override
  String get healthRepairedOne => 'Se reparó 1 parte con la paridad.';

  @override
  String healthRepairedMany(int count) {
    return 'Se repararon $count partes con la paridad.';
  }

  @override
  String get healthRepairFailed => 'No se pudo completar la reparación. Inténtalo de nuevo.';

  @override
  String get healthUnknownFile => 'Archivo desconocido';

  @override
  String get healthScanningButton => 'Analizando...';

  @override
  String get healthScanAgain => 'Analizar de nuevo';

  @override
  String get healthPartsChecked => 'Partes comprobadas';

  @override
  String get healthMissing => 'Faltantes';

  @override
  String get healthUnreadable => 'Ilegibles';

  @override
  String get healthMissingStatus => 'Faltante';

  @override
  String get healthUnreadableStatus => 'Ilegible';

  @override
  String get healthIssuesSection => 'Problemas';

  @override
  String get healthParityInfo => 'Orbit guarda paridad para archivos de varias partes. Reparar reconstruye una parte faltante con las partes que quedan y la paridad. Si falta la paridad o faltan demasiadas partes, Orbit lo indica y no cambia nada.';

  @override
  String get healthRepairing => 'Reparando...';

  @override
  String get healthRepairButton => 'Reparar partes faltantes';

  @override
  String get healthStatusFailed => 'No se pudo completar el análisis. Inténtalo de nuevo.';

  @override
  String get healthStatusChecking => 'Comprobando las partes guardadas...';

  @override
  String get healthStatusNotChecked => 'Aún no comprobado.';

  @override
  String get healthStatusNothingToCheck => 'Aún no hay nada que comprobar.';

  @override
  String get healthStatusAllIntact => 'Todas las partes comprobadas están intactas.';

  @override
  String get healthStatusOneNeedsAttention => '1 parte necesita atención.';

  @override
  String healthStatusManyNeedAttention(int count) {
    return '$count partes necesitan atención.';
  }

  @override
  String get healthLastCheckedReading => 'Leyendo solo el texto cifrado local.';

  @override
  String get healthLastCheckedImportThenScan => 'Importa un archivo y luego analiza de nuevo.';

  @override
  String healthLastChecked(String time) {
    return 'Última comprobación: $time';
  }

  @override
  String get healthRingSemanticsNoParts => 'Salud de la bóveda, ninguna parte comprobada';

  @override
  String healthRingSemanticsPercent(int percent) {
    return 'Salud de la bóveda, $percent por ciento verificado';
  }

  @override
  String get healthVerified => 'verificado';

  @override
  String healthPartStatus(int number, String status) {
    return 'Parte $number · $status';
  }

  @override
  String healthPartStatusWithDetail(int number, String status, String detail) {
    return 'Parte $number · $status · $detail';
  }

  @override
  String get viewerOpenFailed => 'No se pudo abrir este archivo.';

  @override
  String get viewerOpeningFile => 'Abriendo archivo';

  @override
  String get viewerShowImageFailed => 'No se pudo mostrar esta imagen.';

  @override
  String get viewerReadFileFailed => 'No se pudo leer este archivo.';

  @override
  String get viewerReadingDocument => 'Leyendo documento';

  @override
  String get viewerPreviousImage => 'Imagen anterior';

  @override
  String get viewerNextImage => 'Imagen siguiente';

  @override
  String get viewerDoubleTapZoom => 'Toca dos veces para ampliar';

  @override
  String get viewerResetZoom => 'Restablecer zoom';

  @override
  String viewerPageIndicator(int current, int total) {
    return '$current de $total';
  }

  @override
  String viewerPageSemantics(int current, int total, String name) {
    return 'Imagen $current de $total, $name';
  }

  @override
  String get viewerDeleteFailed => 'No se pudo eliminar ese archivo.';

  @override
  String get viewerRestoreFailed => 'No se pudo restaurar ese archivo.';

  @override
  String transfersActiveCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activas',
      one: '1 activa',
    );
    return '$_temp0';
  }

  @override
  String get transfersLoadFailed => 'No se pudieron cargar las transferencias.';

  @override
  String get transfersEmptyTitle => 'No hay nada en tránsito';

  @override
  String get transfersEmptyBody => 'Los archivos que importas aparecen aquí. Las subidas se ejecutan mientras Orbit está abierto y conservan su lugar si sales de esta pantalla.';

  @override
  String get transfersBrowseLibrary => 'Explorar biblioteca';

  @override
  String get transfersActionUnavailable => 'Esa acción no está disponible en este momento.';

  @override
  String get transfersCompletedSection => 'Completadas';

  @override
  String get transfersPreparing => 'Preparando';

  @override
  String get transfersStateUploading => 'Subiendo';

  @override
  String get transfersStateWaiting => 'En espera';

  @override
  String get transfersStatePaused => 'En pausa';

  @override
  String get transfersStateFailed => 'Falló';

  @override
  String get transfersStateComplete => 'Completado';

  @override
  String get transfersStateCancelled => 'Cancelado';

  @override
  String get transfersEstimating => 'Calculando';

  @override
  String transfersSpeedLeft(String speed, String eta) {
    return '$speed · faltan $eta';
  }

  @override
  String transfersPartsProgress(int done, int total) {
    return '$done de $total partes';
  }

  @override
  String transfersBytesProgress(String done, String total) {
    return '$done de $total';
  }

  @override
  String get transfersPausing => 'Pausando…';

  @override
  String get transfersResuming => 'Reanudando…';

  @override
  String get transfersCancelling => 'Cancelando…';

  @override
  String get transfersRetrying => 'Reintentando…';

  @override
  String get transfersPrioritizing => 'Priorizando…';

  @override
  String get transferPause => 'Pausar';

  @override
  String get transferResume => 'Reanudar';

  @override
  String get transferPrioritize => 'Priorizar';

  @override
  String transferCancelSemantics(String name) {
    return 'Cancelar subida de $name';
  }

  @override
  String transferPauseSemantics(String name) {
    return 'Pausar subida de $name';
  }

  @override
  String transferPrioritizeSemantics(String name) {
    return 'Priorizar subida de $name';
  }

  @override
  String transferResumeSemantics(String name) {
    return 'Reanudar subida de $name';
  }

  @override
  String transferRetrySemantics(String name) {
    return 'Reintentar subida de $name';
  }

  @override
  String get filterAll => 'Todo';

  @override
  String get filterImages => 'Imágenes';

  @override
  String get filterVideos => 'Videos';

  @override
  String get filterAudio => 'Audio';

  @override
  String get filterDocuments => 'Documentos';

  @override
  String get filterOther => 'Otros';

  @override
  String get settingsOcrTitle => 'OCR en el dispositivo';

  @override
  String get settingsOcrSubtitle => 'Reconoce texto en fotos y PDF en este teléfono. El texto y las etiquetas se guardan en tu base de datos cifrada y nada se envía a un servidor.';

  @override
  String get settingsOcrSemantics => 'OCR en el dispositivo';

  @override
  String get settingsOcrSaveFailed => 'No se pudo guardar el ajuste de OCR.';

  @override
  String get settingsResilienceSection => 'Resistencia';

  @override
  String get settingsResilientTitle => 'Modo resistente';

  @override
  String get settingsResilientSubtitle => 'Guarda fragmentos de paridad cifrados en un segundo canal privado de Telegram para poder reconstruir partes faltantes. Disponible para bóvedas en Telegram. Vuelve a abrir la bóveda para aplicarlo.';

  @override
  String get settingsResilientSemantics => 'Modo resistente';

  @override
  String get settingsResilientSaveFailed => 'No se pudo guardar el ajuste del modo resistente.';

  @override
  String get viewerOcrTooltip => 'Reconocer texto';

  @override
  String get ocrSheetTitle => 'OCR en el dispositivo';

  @override
  String get ocrNotice => 'Funciona en este teléfono. El texto y las etiquetas reconocidos permanecen en tu base de datos cifrada de la bóveda.';

  @override
  String get ocrScanning => 'Leyendo texto en este dispositivo...';

  @override
  String get ocrUnavailable => 'El OCR en el dispositivo no está disponible en este teléfono.';

  @override
  String get ocrFailed => 'No se pudo leer texto de este archivo.';

  @override
  String get ocrEmpty => 'No se encontró texto en este archivo.';

  @override
  String get ocrBusy => 'El OCR ya está en marcha.';

  @override
  String get ocrRecognizedText => 'Texto reconocido';

  @override
  String get ocrTagsLabel => 'Etiquetas';

  @override
  String get ocrTagFieldHint => 'Añadir una etiqueta';

  @override
  String get ocrTagAddTooltip => 'Añadir etiqueta';

  @override
  String ocrRemoveTagSemantics(String tag) {
    return 'Quitar la etiqueta $tag';
  }

  @override
  String get ocrScanAgain => 'Escanear de nuevo';

  @override
  String get ocrSaveFailed => 'No se pudieron guardar las etiquetas en este teléfono.';

  @override
  String get ocrSave => 'Guardar';

  @override
  String get ocrSaved => 'Guardado en este teléfono.';
}
