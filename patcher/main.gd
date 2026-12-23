extends Control
## Native GUI Launcher, Auto-Patcher, Localization Pack Importer & Updater for SWE1R-Godot.
## Reads original installations strictly read-only, converts assets locally,
## optionally downloads community HD packs (OFF by default), and launches the port.

const CYAN := Color("54d8de")
const GOLD := Color("e3e96b")
const GREEN := Color("62e39a")
const AMBER := Color("ffad5c")
const INK := Color("101e27")
const CARD_BG := Color("0a1721")
const CARD_BORDER := Color("204b5c")
const MUTED := Color("8ca8ad")

const LANG_ORDER := ["en", "de", "fr", "es", "it"]
const LANG_CODES_SHORT := {"en": "EN", "de": "DE", "fr": "FR", "es": "ES", "it": "IT"}
const PACK_LANG_LABELS := {
	"de": "DEUTSCH (DE)",
	"fr": "FRANÇAIS (FR)",
	"es": "ESPAÑOL (ES)",
	"it": "ITALIANO (IT)",
	"en": "ENGLISH (EN)",
}
const PACK_LANG_ORDER := ["de", "fr", "es", "it", "en"]
const GITHUB_RELEASES_API := "https://api.github.com/repos/NuclearMeltdown/swe1r-godot/releases/latest"
const GITHUB_RELEASES_WEB := "https://github.com/NuclearMeltdown/swe1r-godot/releases/latest"

var _root := ""
var _python := ""
var _version := "0.2.3"
var _deck := false
var _last_launch_ms := -10000
var _lang := "en"
var _no_scan := false
var _no_update_check := false
var _sim_update := ""
var _sim_movies := false
var _shot_path := ""
var _shot := false
var _frames := 0

var _pid := -1
var _progress_path := ""
var _last_progress := ""
var _done := false
var _staged := false
var _staged_plan := ""
var _staged_finisher := ""
var _busy_mode := ""
var _check_timer: Timer
var _http: HTTPRequest
var _update_checking := false
var _update_info := {}
var _startup_notice := ""
var _startup_notice_err := false

var _status_state := {
	"installed": false,
	"godot_ready": false,
	"edition": "",
	"source": "",
	"hd_pods": "none",
	"hd_fonts": false,
	"movies": 0,
	"language_packs": {},
	"steam_shortcut": {"steam_found": false, "accounts": [], "installed": false, "steam_running": false, "icon": ""},
}
var _source_info := {"supported": false, "assets_ready": false, "edition": "", "missing": [], "path": ""}

# Header & Update Banner UI
var _title_sub: Label
var _badge: Label
var _badge_box: PanelContainer
var _update_btn: Button
var _lang_opt: OptionButton

var _update_banner: PanelContainer
var _update_lbl: Label
var _update_apply_btn: Button
var _update_notes_btn: Button

# Source card
var _src_card_title: Label
var _chips_row: HBoxContainer
var _source: LineEdit
var _browse_btn: Button
var _src_valid_lbl: Label
var _saves_row: HBoxContainer
var _import_saves_chk: CheckBox
var _import_saves_btn: Button
var _sep_target_chk: CheckBox
var _target_row: HBoxContainer
var _target: LineEdit
var _target_browse: Button

# HD card
var _hd_card_title: Label
var _hd_pods_chk: CheckBox
var _hd_pods_opt: OptionButton
var _hd_fonts_chk: CheckBox
var _hd_note: Label

# Localization card
var _loc_card_title: Label
var _loc_lang_lbl: Label
var _loc_lang_opt: OptionButton
var _loc_dir_btn: Button
var _loc_zip_btn: Button
var _loc_remove_btn: Button
var _loc_note: Label

# Steam card
var _steam_card_title: Label
var _steam_shortcut_chk: CheckBox
var _steam_shortcut_btn: Button
var _steam_note: Label

# Footer
var _sub_box: VBoxContainer
var _sub_lbl: Label
var _sub_bar: ProgressBar
var _bar: ProgressBar
var _status: Label
var _install: Button
var _play: Button
var _quit: Button

var _picker := FileDialog.new()
var _zip_picker := FileDialog.new()
var _pick_action := ""
var _inputs: Array[Control] = []


const STRINGS := {
	"en": {
		"sub": "Unofficial Godot 4 Engine Port  ·  Local Asset Patcher & Launcher",
		"ready_badge": "READY TO PLAY",
		"setup_badge": "SETUP REQUIRED",
		"src_title": "1. ORIGINAL PC GAME FOLDER  (STEAM / GOG / CD)",
		"detected": "Detected:",
		"src_ph": "Browse to folder containing SWEP1RCR.EXE and data/ ...",
		"browse": "BROWSE...",
		"src_checking": "Select your legally owned Steam or GOG install folder (read-only).",
		"src_ok": "✓ Valid %s installation verified — original files stay untouched.",
		"src_missing_exe": "⚠ Assets found, but SWEP1RCR.EXE build is unsupported: %s",
		"src_incomplete": "⚠ Incomplete game folder — missing: %s",
		"saves_default": "Import existing original save files (.sav / tgfd.dat, non-destructive)",
		"saves_found": "Import existing saves (%s — keeps existing port saves)",
		"saves_btn": "IMPORT SAVES...",
		"sep_target": "Install into a separate target folder instead of this launcher folder",
		"target_ph": "New empty folder for portable port install",
		"hd_title": "2. OPTIONAL COMMUNITY HD PACKS  (OFF BY DEFAULT)",
		"hd_pods": "HD Pod Models  (SWE1R-model-overhaul by Digger)",
		"hd_full": "Full (~6.4 MB)",
		"hd_lite": "Lite (Lower poly)",
		"hd_fonts": "HD UI Fonts  (SW_RACER_RE crisp bitmap atlases)",
		"hd_note": "Optional downloads from GitHub. Off by default for stock 1999 visuals. You can add or remove HD packs anytime.",
		"loc_title": "3. LANGUAGES & LOCALIZATION PACKS  (MENUS BUILT-IN: EN · DE · FR · ES · IT)",
		"loc_lang": "Target language:",
		"loc_dir": "IMPORT FOLDER...",
		"loc_zip": "IMPORT ZIP...",
		"loc_remove": "REMOVE",
		"loc_note_idle": "All 5 menu languages are built in. For native voices/cutscenes or custom racer.tab, import your own folder or ZIP.",
		"loc_note_installed": "✓ Voice/video packs installed — %s",
		"loc_starting": "Importing %s localization pack ...",
		"loc_removing": "Removing %s localization pack ...",
		"loc_need_install": "Please run PATCH & INSTALL before importing voice or cutscene packs.",
		"steam_title": "4. STEAM DECK / GAMING MODE SHORTCUT",
		"steam_chk": "Add SWE1R-Godot to Steam automatically after patching (Gaming Mode)",
		"steam_btn_add": "ADD TO STEAM",
		"steam_btn_upd": "UPDATE SHORTCUT",
		"steam_note_idle": "Adds a native Linux Non-Steam shortcut (no Proton) with SWE1R cover art + Godot badge via shortcuts.vdf. Closes Steam safely while saving.",
		"steam_note_ok": "✓ Registered in Steam with SWE1R artwork + Godot badge — launch directly from Gaming Mode.",
		"steam_starting": "Adding SWE1R-Godot to Steam (closing Steam safely if running) ...",
		"upd_available_tpl": "⬆ Update available: v%s → v%s  (%s)",
		"upd_btn_apply": "UPDATE NOW",
		"upd_btn_notes": "CHANGELOG",
		"upd_downloading": "Downloading & staging update v%s ...",
		"upd_checking": "Checking GitHub for updates ...",
		"upd_uptodate": "✓ SWE1R-Godot v%s is up to date.",
		"upd_check_err": "⚠ Could not check for updates: %s",
		"upd_done_banner": "✓ Updated to v%s — asset data and settings preserved.",
		"upd_err_banner": "⚠ Previous update failed: %s",
		"upd_git_warn": "Git development checkout detected — update using git pull.",
		"btn_patch": "PATCH & INSTALL",
		"btn_repatch": "RE-PATCH ASSETS",
		"btn_hd": "APPLY HD PACKS",
		"btn_play": "PLAY GAME",
		"btn_quit": "QUIT",
		"status_ready_tpl": "Patched (%s) · HD Pods: %s · HD Fonts: %s · Cutscenes: %d",
		"clip_progress_tpl": "Cutscene %d/%d: %s  (%d%%)",
		"status_idle": "Choose your original Steam or GOG folder above, then click PATCH & INSTALL.",
		"status_need_src": "Please select a valid original Steam or GOG game folder first.",
		"status_need_tgt": "Please choose a separate destination folder.",
		"status_starting": "Starting local conversion (original install is read-only) ...",
		"status_starting_hd": "Downloading & applying selected optional HD packs ...",
		"status_failed": "Process aborted. Check installer-logs/ for details.",
		"off": "Off",
		"on": "On",
		"records": "records",
	},
	"de": {
		"sub": "Inoffizieller Godot-4-Engine-Port  ·  Lokaler Asset-Patcher & Launcher",
		"ready_badge": "SPIELBEREIT",
		"setup_badge": "EINRICHTUNG NÖTIG",
		"src_title": "1. ORIGINAL-SPIELORDNER  (STEAM / GOG / CD)",
		"detected": "Gefunden:",
		"src_ph": "Ordner mit SWEP1RCR.EXE und data/ auswählen ...",
		"browse": "DURCHSUCHEN...",
		"src_checking": "Legal erworbene Steam- oder GOG-Installation wählen (wird nur gelesen).",
		"src_ok": "✓ Gültige %s-Installation erkannt — Originaldateien bleiben unverändert.",
		"src_missing_exe": "⚠ Spieldaten gefunden, aber SWEP1RCR.EXE nicht unterstützt: %s",
		"src_incomplete": "⚠ Unvollständiger Spielordner — fehlt: %s",
		"saves_default": "Vorhandene Original-Spielstände importieren (.sav / tgfd.dat, sicher)",
		"saves_found": "Vorhandene Spielstände importieren (%s — behält Port-Saves)",
		"saves_btn": "SAVES IMPORTIEREN...",
		"sep_target": "Port stattdessen in einen eigenen Zielordner installieren",
		"target_ph": "Neuer leerer Zielordner für den Port",
		"hd_title": "2. OPTIONALE COMMUNITY-HD-PAKETE  (STANDARDMÄSSIG AUS)",
		"hd_pods": "HD-Pod-Modelle  (SWE1R-model-overhaul von Digger)",
		"hd_full": "Full (~6,4 MB)",
		"hd_lite": "Lite (Weniger Polygone)",
		"hd_fonts": "HD-UI-Schriften  (SW_RACER_RE scharfe Bitmap-Atlanten)",
		"hd_note": "Optionale Downloads von GitHub. Standardmäßig deaktiviert für originalgetreuen Look; jederzeit an-/abwählbar.",
		"loc_title": "3. SPRACHEN & SPRACHPAKETE  (MENÜS INTEGRIERT: EN · DE · FR · ES · IT)",
		"loc_lang": "Zielsprache:",
		"loc_dir": "ORDNER IMPORTIEREN...",
		"loc_zip": "ZIP IMPORTIEREN...",
		"loc_remove": "ENTFERNEN",
		"loc_note_idle": "Alle 5 Menüsprachen sind integriert. Für native Sprachausgabe/Videos oder eigenes racer.tab Ordner oder ZIP importieren.",
		"loc_note_installed": "✓ Sprach-/Videopakete installiert — %s",
		"loc_starting": "Importiere Sprachpaket (%s) ...",
		"loc_removing": "Entferne Sprachpaket (%s) ...",
		"loc_need_install": "Bitte zuerst PATCHEN & EINRICHTEN ausführen, bevor Sprachpakete importiert werden.",
		"steam_title": "4. STEAM DECK / GAMING-MODE-VERKNÜPFUNG",
		"steam_chk": "SWE1R-Godot nach dem Patchen automatisch zu Steam hinzufügen (Gaming Mode)",
		"steam_btn_add": "ZU STEAM HINZUFÜGEN",
		"steam_btn_upd": "SHORTCUT AKTUALISIEREN",
		"steam_note_idle": "Legt einen nativen Linux-Steam-Eintrag (ohne Proton) samt SWE1R-Cover + Godot-Badge in shortcuts.vdf an. Beendet Steam beim Speichern sicher.",
		"steam_note_ok": "✓ In Steam inkl. SWE1R-Cover + Godot-Badge eingetragen — direkt im Gaming Mode startbar.",
		"steam_starting": "Füge SWE1R-Godot zu Steam hinzu (beendet laufendes Steam sicher) ...",
		"upd_available_tpl": "⬆ Update verfügbar: v%s → v%s  (%s)",
		"upd_btn_apply": "JETZT UPDATEN",
		"upd_btn_notes": "CHANGELOG",
		"upd_downloading": "Lade & bereite Update v%s vor ...",
		"upd_checking": "Suche auf GitHub nach Updates ...",
		"upd_uptodate": "✓ SWE1R-Godot v%s ist auf dem neuesten Stand.",
		"upd_check_err": "⚠ Update-Prüfung fehlgeschlagen: %s",
		"upd_done_banner": "✓ Auf v%s aktualisiert — Spieldaten und Einstellungen blieben erhalten.",
		"upd_err_banner": "⚠ Vorheriges Update fehlgeschlagen: %s",
		"upd_git_warn": "Git-Entwicklungsordner erkannt — bitte über git pull aktualisieren.",
		"btn_patch": "PATCHEN & EINRICHTEN",
		"btn_repatch": "ASSETS NEU PATCHEN",
		"btn_hd": "HD-PAKETE ANWENDEN",
		"btn_play": "SPIEL STARTEN",
		"btn_quit": "BEENDEN",
		"status_ready_tpl": "Gepatcht (%s) · HD-Pods: %s · HD-Schriften: %s · Videos: %d",
		"clip_progress_tpl": "Zwischensequenz %d/%d: %s  (%d%%)",
		"status_idle": "Steam- oder GOG-Spielordner wählen und auf PATCHEN & EINRICHTEN klicken.",
		"status_need_src": "Bitte zuerst einen gültigen Steam- oder GOG-Spielordner auswählen.",
		"status_need_tgt": "Bitte einen separaten Zielordner angeben.",
		"status_starting": "Starte lokale Konvertierung (Original wird nur gelesen) ...",
		"status_starting_hd": "Lade und installiere gewählte optionale HD-Pakete ...",
		"status_failed": "Vorgang abgebrochen. Details siehe Ordner installer-logs/.",
		"off": "Aus",
		"on": "An",
		"records": "Rekorde",
	},
	"fr": {
		"sub": "Portage non officiel sous Godot 4  ·  Patcheur local & Lanceur",
		"ready_badge": "PRÊT À JOUER",
		"setup_badge": "CONFIGURATION REQUISE",
		"src_title": "1. DOSSIER DU JEU ORIGINAL  (STEAM / GOG / CD)",
		"detected": "Détecté :",
		"src_ph": "Choisir le dossier contenant SWEP1RCR.EXE et data/ ...",
		"browse": "PARCOURIR...",
		"src_checking": "Sélectionnez votre installation légale Steam ou GOG (lecture seule).",
		"src_ok": "✓ Installation %s valide vérifiée — fichiers originaux intacts.",
		"src_missing_exe": "⚠ Données trouvées mais version SWEP1RCR.EXE non prise en charge : %s",
		"src_incomplete": "⚠ Dossier incomplet — éléments manquants : %s",
		"saves_default": "Importer les sauvegardes d'origine (.sav / tgfd.dat, sans écraser)",
		"saves_found": "Importer les sauvegardes (%s — conserve les sauvegardes du port)",
		"saves_btn": "IMPORTER SAVES...",
		"sep_target": "Installer dans un dossier cible distinct de ce lanceur",
		"target_ph": "Nouveau dossier vide pour l'installation",
		"hd_title": "2. PACKS HD COMMUNAUTAIRES OPTIONNELS  (DÉSACTIVÉS PAR DÉFAUT)",
		"hd_pods": "Modèles HD des modules  (SWE1R-model-overhaul par Digger)",
		"hd_full": "Complet (~6,4 Mo)",
		"hd_lite": "Léger (Moins de polys)",
		"hd_fonts": "Polices UI HD  (Atlas SW_RACER_RE haute netteté)",
		"hd_note": "Téléchargements optionnels depuis GitHub. Désactivés par défaut pour le rendu 1999 ; modifiables à tout moment.",
		"loc_title": "3. LANGUES & PACKS DE LOCALISATION  (MENUS INTÉGRÉS : EN · DE · FR · ES · IT)",
		"loc_lang": "Langue cible :",
		"loc_dir": "IMPORTER DOSSIER...",
		"loc_zip": "IMPORTER ZIP...",
		"loc_remove": "SUPPRIMER",
		"loc_note_idle": "Les 5 langues de menu sont incluses. Pour les voix/cinématiques ou un racer.tab perso, importez un dossier ou ZIP.",
		"loc_note_installed": "✓ Packs voix/vidéo installés — %s",
		"loc_starting": "Importation du pack de langue %s ...",
		"loc_removing": "Suppression du pack %s ...",
		"loc_need_install": "Veuillez d'abord exécuter PATCHER & INSTALLER avant d'importer un pack audio.",
		"steam_title": "4. RACCOURCI STEAM DECK / GAMING MODE",
		"steam_chk": "Ajouter SWE1R-Godot à Steam automatiquement après le patch",
		"steam_btn_add": "AJOUTER À STEAM",
		"steam_btn_upd": "METTRE À JOUR",
		"steam_note_idle": "Ajoute un raccourci Linux natif (sans Proton) avec jaquette SWE1R + badge Godot dans shortcuts.vdf.",
		"steam_note_ok": "✓ Enregistré dans Steam avec visuels SWE1R — lançable depuis le Gaming Mode.",
		"steam_starting": "Ajout de SWE1R-Godot à Steam (fermeture propre de Steam si ouvert) ...",
		"upd_available_tpl": "⬆ Mise à jour disponible : v%s → v%s  (%s)",
		"upd_btn_apply": "METTRE À JOUR",
		"upd_btn_notes": "NOTES",
		"upd_downloading": "Téléchargement et préparation v%s ...",
		"upd_checking": "Recherche de mises à jour sur GitHub ...",
		"upd_uptodate": "✓ SWE1R-Godot v%s est à jour.",
		"upd_check_err": "⚠ Échec de vérification des mises à jour : %s",
		"upd_done_banner": "✓ Mis à jour vers v%s — données et réglages conservés.",
		"upd_err_banner": "⚠ La mise à jour précédente a échoué : %s",
		"upd_git_warn": "Dépôt Git détecté — mettez à jour avec git pull.",
		"btn_patch": "PATCHER & INSTALLER",
		"btn_repatch": "RE-PATCHER",
		"btn_hd": "APPLIQUER PACKS HD",
		"btn_play": "JOUER",
		"btn_quit": "QUITTER",
		"status_ready_tpl": "Prêt (%s) · Pods HD : %s · Polices HD : %s · Vidéos : %d",
		"clip_progress_tpl": "Cinématique %d/%d : %s  (%d%%)",
		"status_idle": "Choisissez votre dossier Steam ou GOG ci-dessus, puis cliquez sur PATCHER & INSTALLER.",
		"status_need_src": "Veuillez d'abord sélectionner un dossier Steam ou GOG valide.",
		"status_need_tgt": "Veuillez indiquer un dossier cible distinct.",
		"status_starting": "Conversion locale en cours (l'original reste en lecture seule) ...",
		"status_starting_hd": "Téléchargement et installation des packs HD ...",
		"status_failed": "Opération annulée. Détails dans installer-logs/.",
		"off": "Non",
		"on": "Oui",
		"records": "records",
	},
	"es": {
		"sub": "Adaptación no oficial en Godot 4  ·  Parcheador local y Lanzador",
		"ready_badge": "LISTO PARA JUGAR",
		"setup_badge": "CONFIGURACIÓN REQUERIDA",
		"src_title": "1. CARPETA ORIGINAL DEL JUEGO  (STEAM / GOG / CD)",
		"detected": "Detectado:",
		"src_ph": "Buscar carpeta con SWEP1RCR.EXE y data/ ...",
		"browse": "EXAMINAR...",
		"src_checking": "Selecciona tu copia legal de Steam o GOG (solo lectura).",
		"src_ok": "✓ Instalación %s verificada — los archivos originales quedan intactos.",
		"src_missing_exe": "⚠ Datos encontrados, pero SWEP1RCR.EXE no es compatible: %s",
		"src_incomplete": "⚠ Carpeta incompleta — falta: %s",
		"saves_default": "Importar partidas originales (.sav / tgfd.dat, seguro)",
		"saves_found": "Importar partidas (%s — conserva las actuales)",
		"saves_btn": "IMPORTAR SAVES...",
		"sep_target": "Instalar en otra carpeta en lugar de esta carpeta del lanzador",
		"target_ph": "Carpeta nueva vacía para la instalación",
		"hd_title": "2. PACKS HD OPCIONALES  (DESACTIVADOS POR DEFECTO)",
		"hd_pods": "Modelos HD de vainas  (SWE1R-model-overhaul por Digger)",
		"hd_full": "Completo (~6,4 MB)",
		"hd_lite": "Ligero (Menos polígonos)",
		"hd_fonts": "Fuentes HD de interfaz  (SW_RACER_RE alta definición)",
		"hd_note": "Descargas opcionales desde GitHub. Desactivado por defecto para aspecto original de 1999.",
		"loc_title": "3. IDIOMAS Y PACKS DE LOCALIZACIÓN  (MENÚS: EN · DE · FR · ES · IT)",
		"loc_lang": "Idioma destino:",
		"loc_dir": "IMPORTAR CARPETA...",
		"loc_zip": "IMPORTAR ZIP...",
		"loc_remove": "ELIMINAR",
		"loc_note_idle": "Los 5 idiomas de menú están incluidos. Para voces/vídeos nativos o racer.tab propio, importa carpeta o ZIP.",
		"loc_note_installed": "✓ Packs de voz/vídeo instalados — %s",
		"loc_starting": "Importando pack de localización (%s) ...",
		"loc_removing": "Eliminando pack de localización (%s) ...",
		"loc_need_install": "Ejecuta primero PARCHEAR E INSTALAR antes de importar packs de idioma.",
		"steam_title": "4. ACCESO DIRECTO STEAM DECK / GAMING MODE",
		"steam_chk": "Añadir SWE1R-Godot a Steam automáticamente tras parchear",
		"steam_btn_add": "AÑADIR A STEAM",
		"steam_btn_upd": "ACTUALIZAR ACCESO",
		"steam_note_idle": "Crea un acceso nativo Linux (sin Proton) con carátula SWE1R + insignia Godot en shortcuts.vdf.",
		"steam_note_ok": "✓ Registrado en Steam con carátula SWE1R — ejecutable en Gaming Mode.",
		"steam_starting": "Añadiendo SWE1R-Godot a Steam (cerrando Steam de forma segura) ...",
		"upd_available_tpl": "⬆ Actualización disponible: v%s → v%s  (%s)",
		"upd_btn_apply": "ACTUALIZAR",
		"upd_btn_notes": "CAMBIOS",
		"upd_downloading": "Descargando y preparando actualización v%s ...",
		"upd_checking": "Buscando actualizaciones en GitHub ...",
		"upd_uptodate": "✓ SWE1R-Godot v%s está actualizado.",
		"upd_check_err": "⚠ Error al buscar actualizaciones: %s",
		"upd_done_banner": "✓ Actualizado a v%s — datos y ajustes conservados.",
		"upd_err_banner": "⚠ Error en la actualización anterior: %s",
		"upd_git_warn": "Repositorio Git detectado — actualiza con git pull.",
		"btn_patch": "PARCHEAR E INSTALAR",
		"btn_repatch": "RE-PARCHEAR",
		"btn_hd": "APLICAR PACKS HD",
		"btn_play": "JUGAR",
		"btn_quit": "SALIR",
		"status_ready_tpl": "Parcheado (%s) · Pods HD: %s · Fuentes HD: %s · Vídeos: %d",
		"clip_progress_tpl": "Cinemática %d/%d: %s  (%d%%)",
		"status_idle": "Elige tu carpeta Steam o GOG arriba y pulsa PARCHEAR E INSTALAR.",
		"status_need_src": "Selecciona primero una carpeta válida de Steam o GOG.",
		"status_need_tgt": "Elige una carpeta de destino separada.",
		"status_starting": "Iniciando conversión local (copia original intacta) ...",
		"status_starting_hd": "Descargando y aplicando packs HD opcionales ...",
		"status_failed": "Proceso cancelado. Consulta installer-logs/ para detalles.",
		"off": "No",
		"on": "Sí",
		"records": "récords",
	},
	"it": {
		"sub": "Porting non ufficiale su Godot 4  ·  Patcher locale e Launcher",
		"ready_badge": "PRONTO PER GIOCARE",
		"setup_badge": "CONFIGURAZIONE NECESSARIA",
		"src_title": "1. CARTELLA ORIGINALE DEL GIOCO  (STEAM / GOG / CD)",
		"detected": "Rilevato:",
		"src_ph": "Seleziona la cartella con SWEP1RCR.EXE e data/ ...",
		"browse": "SFOGLIA...",
		"src_checking": "Seleziona la tua installazione legale Steam o GOG (sola lettura).",
		"src_ok": "✓ Installazione %s valida — i file originali restano intatti.",
		"src_missing_exe": "⚠ File trovati, ma build SWEP1RCR.EXE non supportata: %s",
		"src_incomplete": "⚠ Cartella incompleta — mancante: %s",
		"saves_default": "Importa salvataggi originali (.sav / tgfd.dat, sicuro)",
		"saves_found": "Importa salvataggi (%s — mantiene i salvataggi del port)",
		"saves_btn": "IMPORTA SALVATAGGI...",
		"sep_target": "Installa in una cartella separata anziché in questa cartella",
		"target_ph": "Nuova cartella vuota per il port",
		"hd_title": "2. PACCHETTI HD OPZIONALI  (DISATTIVATI PER IMPOSTAZIONE)",
		"hd_pods": "Modelli HD sgusci  (SWE1R-model-overhaul di Digger)",
		"hd_full": "Completo (~6,4 MB)",
		"hd_lite": "Leggero (Meno poligoni)",
		"hd_fonts": "Font UI HD  (SW_RACER_RE alta definizione)",
		"hd_note": "Download opzionali da GitHub. Disattivati per aspetto originale 1999; modificabili in ogni momento.",
		"loc_title": "3. LINGUE & PACCHETTI LOCALIZZAZIONE  (MENU: EN · DE · FR · ES · IT)",
		"loc_lang": "Lingua:",
		"loc_dir": "IMPORTA CARTELLA...",
		"loc_zip": "IMPORTA ZIP...",
		"loc_remove": "RIMUOVI",
		"loc_note_idle": "Tutte le 5 lingue menu sono incluse. Per voci/filmati nativi o racer.tab personale, importa cartella o ZIP.",
		"loc_note_installed": "✓ Pacchetti voci/video installati — %s",
		"loc_starting": "Importazione pacchetto lingua %s ...",
		"loc_removing": "Rimozione pacchetto lingua %s ...",
		"loc_need_install": "Esegui prima PATCH & INSTALLA prima di importare pacchetti voci o video.",
		"steam_title": "4. SCORCIATOIA STEAM DECK / GAMING MODE",
		"steam_chk": "Aggiungi SWE1R-Godot a Steam automaticamente dopo la patch",
		"steam_btn_add": "AGGIUNGI A STEAM",
		"steam_btn_upd": "AGGIORNA SCORCIATOIA",
		"steam_note_idle": "Aggiunge un collegamento Linux nativo (senza Proton) con copertina SWE1R + badge Godot in shortcuts.vdf.",
		"steam_note_ok": "✓ Registrato in Steam con grafica SWE1R — avviabile in Gaming Mode.",
		"steam_starting": "Aggiunta di SWE1R-Godot a Steam (chiusura sicura di Steam) ...",
		"upd_available_tpl": "⬆ Aggiornamento disponibile: v%s → v%s  (%s)",
		"upd_btn_apply": "AGGIORNA ORA",
		"upd_btn_notes": "CHANGELOG",
		"upd_downloading": "Download e preparazione v%s ...",
		"upd_checking": "Controllo aggiornamenti su GitHub ...",
		"upd_uptodate": "✓ SWE1R-Godot v%s è già aggiornato.",
		"upd_check_err": "⚠ Controllo aggiornamenti fallito: %s",
		"upd_done_banner": "✓ Aggiornato alla v%s — dati e impostazioni mantenuti.",
		"upd_err_banner": "⚠ Aggiornamento precedente fallito: %s",
		"upd_git_warn": "Repository Git rilevato — aggiorna tramite git pull.",
		"btn_patch": "PATCH & INSTALLA",
		"btn_repatch": "RIAPPLICA PATCH",
		"btn_hd": "APPLICA PACK HD",
		"btn_play": "GIOCA",
		"btn_quit": "ESCI",
		"status_ready_tpl": "Pronto (%s) · Pod HD: %s · Font HD: %s · Video: %d",
		"clip_progress_tpl": "Filmato %d/%d: %s  (%d%%)",
		"status_idle": "Scegli sopra la cartella Steam o GOG, poi premi PATCH & INSTALLA.",
		"status_need_src": "Seleziona prima una cartella valida di Steam o GOG.",
		"status_need_tgt": "Indica una cartella di destinazione separata.",
		"status_starting": "Conversione locale avviata (i file originali restano intatti) ...",
		"status_starting_hd": "Download e installazione dei pacchetti HD ...",
		"status_failed": "Operazione annullata. Dettagli in installer-logs/.",
		"off": "No",
		"on": "Sì",
		"records": "record",
	},
}


func _t(key: String) -> String:
	return str(STRINGS.get(_lang, STRINGS["en"]).get(key, STRINGS["en"].get(key, key)))


static func _resolve_root() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--root="):
			var explicit := arg.trim_prefix("--root=").strip_edges()
			if not explicit.is_empty():
				return explicit.trim_suffix("/").trim_suffix("\\")
	var res_dir := ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\")
	if not res_dir.is_empty() and DirAccess.dir_exists_absolute(res_dir.path_join("../tools")) \
			and FileAccess.file_exists(res_dir.path_join("../VERSION")):
		return res_dir.get_base_dir()
	var exe_dir := OS.get_executable_path().get_base_dir().trim_suffix("/").trim_suffix("\\")
	if exe_dir.get_file().to_lower() == "engine":
		return exe_dir.get_base_dir()
	if DirAccess.dir_exists_absolute(exe_dir.path_join("tools")) or FileAccess.file_exists(exe_dir.path_join("VERSION")):
		return exe_dir
	return exe_dir.get_base_dir()


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--compose-artwork"):
		var art_ok := _run_compose_artwork(OS.get_cmdline_user_args())
		get_tree().quit(0 if art_ok else 1)
		return
	_root = _resolve_root()
	_apply_window_icon()
	_apply_window_title()
	get_window().title_changed.connect(_apply_window_title)
	_deck = OS.has_environment("SteamDeck") or OS.get_cmdline_user_args().has("--steam-deck")
	_python = _root.path_join("tools/venv/Scripts/python.exe" if OS.get_name() == "Windows" else ".runtime/venv/bin/python")
	_version = _read_version()
	var sys_lang := OS.get_locale_language().left(2).to_lower()
	_lang = sys_lang if sys_lang in STRINGS else "en"

	var arg_source := ""
	var arg_pods := false
	var arg_pods_lite := false
	var arg_fonts := false
	var fresh_preview := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--python="): _python = arg.trim_prefix("--python=")
		elif arg.begins_with("--source="): arg_source = arg.trim_prefix("--source=")
		elif arg.begins_with("--lang="): _lang = arg.trim_prefix("--lang=").to_lower()
		elif arg == "--no-scan": _no_scan = true
		elif arg == "--no-update-check": _no_update_check = true
		elif arg.begins_with("--simulate-update="): _sim_update = arg.trim_prefix("--simulate-update=").strip_edges()
		elif arg == "--simulate-movies": _sim_movies = true
		elif arg == "--fresh": fresh_preview = true
		elif arg == "--check-hd-pods": arg_pods = true
		elif arg == "--hd-lite":
			arg_pods = true
			arg_pods_lite = true
		elif arg == "--check-hd-fonts": arg_fonts = true
		elif arg == "--shot":
			_shot = true
			_shot_path = _root.path_join("patcher-preview.png")
		elif arg.begins_with("--shot="):
			_shot = true
			_shot_path = arg.trim_prefix("--shot=")
	if _lang not in STRINGS:
		_lang = "en"

	Engine.max_fps = 60
	_apply_theme()
	_build_ui()

	_check_timer = Timer.new()
	_check_timer.one_shot = true
	_check_timer.wait_time = 0.25
	_check_timer.timeout.connect(_validate_source_now)
	add_child(_check_timer)

	_http = HTTPRequest.new()
	_http.timeout = 8.0
	_http.request_completed.connect(_on_update_http_completed)
	add_child(_http)

	add_child(_picker)
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.use_native_dialog = true
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_picker.dir_selected.connect(_on_dir_selected)

	add_child(_zip_picker)
	_zip_picker.access = FileDialog.ACCESS_FILESYSTEM
	_zip_picker.use_native_dialog = true
	_zip_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_zip_picker.filters = PackedStringArray(["*.zip ; ZIP Archives"])
	_zip_picker.file_selected.connect(func(p: String):
		_run_import_lang(p))

	_consume_last_update_report()

	if not fresh_preview:
		_refresh_install_status()
	if not arg_source.is_empty():
		_source.text = arg_source
		_validate_source_now()
	elif not _no_scan and FileAccess.file_exists(_python):
		_scan()
	elif not _source.text.is_empty():
		_validate_source_now()

	if arg_pods:
		_hd_pods_chk.button_pressed = true
		_hd_pods_opt.select(1 if arg_pods_lite else 0)
	if arg_fonts:
		_hd_fonts_chk.button_pressed = true

	if not _sim_update.is_empty():
		_update_info = {
			"ok": true,
			"current": _version,
			"latest": _sim_update,
			"update_available": true,
			"asset_name": "swe1r-godot-v%s-win64.zip" % _sim_update,
			"asset_size": 98_500_000,
			"asset_url": GITHUB_RELEASES_WEB,
			"release_url": GITHUB_RELEASES_WEB,
		}
	elif not _shot and not _no_update_check:
		_start_update_check(false)

	_apply_language()
	_sync_controls()
	if _sim_movies:
		_sub_box.visible = true
		_sub_lbl.text = _t("clip_progress_tpl") % [2, 12, "TextCrawl", 64]
		_sub_bar.value = 64.0
		_bar.value = 61.0
		_status.text = "Converting cutscenes (2/12): TextCrawl (64%)"
		_status.add_theme_color_override("font_color", CYAN)
	_install.grab_focus.call_deferred()
	_apply_window_icon.call_deferred()
	_apply_window_title.call_deferred()
	queue_redraw()


func _read_version() -> String:
	var vp := _root.path_join("VERSION")
	if FileAccess.file_exists(vp):
		var v := FileAccess.get_file_as_string(vp).strip_edges().trim_prefix("v").trim_prefix("V")
		if not v.is_empty():
			return v
	return "0.2.3"


func _consume_last_update_report() -> void:
	var staging := _root.path_join(".update-staging")
	var lp := _root.path_join("installer-logs/last-update.json")
	if FileAccess.file_exists(lp):
		if DirAccess.dir_exists_absolute(staging) and FileAccess.file_exists(_python):
			OS.execute(_python, PackedStringArray(["-c", "import shutil, sys; shutil.rmtree(sys.argv[1], True)", staging]))
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(lp))
		var dir := DirAccess.open(_root.path_join("installer-logs"))
		if dir:
			dir.rename("last-update.json", "last-update-seen.json")
		if parsed is Dictionary:
			if bool(parsed.get("ok", false)):
				_startup_notice = _t("upd_done_banner") % str(parsed.get("to", _version))
				_startup_notice_err = false
			else:
				_startup_notice = _t("upd_err_banner") % str(parsed.get("error", ""))
				_startup_notice_err = true


func _apply_theme() -> void:
	var theme_res := Theme.new()
	theme_res.default_font_size = 17
	for kind in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		if kind == "disabled":
			box.bg_color = Color("0a131a")
			box.border_color = Color("1b323d")
		else:
			box.bg_color = Color("183847") if kind in ["hover", "focus", "pressed"] else INK
			box.border_color = GOLD if kind in ["hover", "focus"] else CYAN.darkened(0.42)
		box.set_border_width_all(2)
		box.set_corner_radius_all(4)
		box.content_margin_left = 14
		box.content_margin_right = 14
		box.content_margin_top = 8
		box.content_margin_bottom = 8
		theme_res.set_stylebox(kind, "Button", box)
		var opt_box := box.duplicate()
		opt_box.content_margin_right = 26
		theme_res.set_stylebox(kind, "OptionButton", opt_box)
		var chk_box := StyleBoxFlat.new()
		chk_box.bg_color = Color("122a38") if kind in ["hover", "focus", "pressed"] else Color(0, 0, 0, 0)
		chk_box.set_corner_radius_all(4)
		chk_box.content_margin_left = 8
		chk_box.content_margin_right = 10
		chk_box.content_margin_top = 5
		chk_box.content_margin_bottom = 5
		theme_res.set_stylebox(kind, "CheckBox", chk_box)

	for kind in ["normal", "focus", "read_only"]:
		var field := StyleBoxFlat.new()
		field.bg_color = Color("061119")
		field.border_color = GOLD if kind == "focus" else CYAN.darkened(0.55)
		field.set_border_width_all(2)
		field.set_corner_radius_all(4)
		field.content_margin_left = 10
		field.content_margin_right = 10
		field.content_margin_top = 8
		field.content_margin_bottom = 8
		theme_res.set_stylebox(kind, "LineEdit", field)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color("061119")
	bar_bg.border_color = CARD_BORDER
	bar_bg.set_border_width_all(2)
	bar_bg.set_corner_radius_all(4)
	theme_res.set_stylebox("background", "ProgressBar", bar_bg)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = CYAN
	bar_fg.set_corner_radius_all(3)
	theme_res.set_stylebox("fill", "ProgressBar", bar_fg)

	theme_res.set_color("font_color", "Button", GOLD)
	theme_res.set_color("font_hover_color", "Button", Color("ffffff"))
	theme_res.set_color("font_disabled_color", "Button", Color("486369"))
	theme_res.set_color("font_color", "CheckBox", Color("e4eff0"))
	theme_res.set_color("font_hover_color", "CheckBox", GOLD)
	theme_res.set_color("font_pressed_color", "CheckBox", CYAN)
	theme_res.set_color("font_disabled_color", "CheckBox", Color("5b787e"))
	theme_res.set_icon("unchecked", "CheckBox", _checkbox_tex(false, false))
	theme_res.set_icon("checked", "CheckBox", _checkbox_tex(true, false))
	theme_res.set_icon("unchecked_disabled", "CheckBox", _checkbox_tex(false, true))
	theme_res.set_icon("checked_disabled", "CheckBox", _checkbox_tex(true, true))
	theme_res.set_constant("h_separation", "CheckBox", 10)
	theme_res.set_color("font_color", "OptionButton", CYAN)
	theme_res.set_color("font_color", "Label", Color("d2e0df"))
	theme = theme_res


static func _checkbox_tex(is_checked: bool, disabled: bool) -> ImageTexture:
	var s := 20
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var bg := Color("07131c") if not is_checked else (Color("2b636b") if disabled else CYAN)
	var border := Color("2e5563") if disabled else (GOLD if is_checked else CYAN)
	img.fill(Color(0, 0, 0, 0))
	for y in range(1, s - 1):
		for x in range(1, s - 1):
			var edge := (x <= 2 or x >= s - 3 or y <= 2 or y >= s - 3)
			img.set_pixel(x, y, border if edge else bg)
	if is_checked:
		var ink := Color("061119")
		var pts := [Vector2i(5, 10), Vector2i(6, 11), Vector2i(7, 12), Vector2i(8, 13),
			Vector2i(9, 12), Vector2i(10, 11), Vector2i(11, 10), Vector2i(12, 9), Vector2i(13, 8), Vector2i(14, 7)]
		for p in pts:
			for dy in range(-1, 2):
				for dx in range(0, 2):
					if p.x + dx < s - 2 and p.y + dy < s - 2:
						img.set_pixel(p.x + dx, p.y + dy, ink)
	return ImageTexture.create_from_image(img)


func _show_steam_card() -> bool:
	return _deck or OS.get_name() == "Linux"


func _build_ui() -> void:
	var compact := true
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	col.add_child(hdr)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	hdr.add_child(title_box)
	_label(title_box, "SWE1R-GODOT", 36, GOLD)
	_title_sub = _label(title_box, "", 15, CYAN)

	var hdr_right := HBoxContainer.new()
	hdr_right.add_theme_constant_override("separation", 10)
	hdr_right.alignment = BoxContainer.ALIGNMENT_END
	hdr_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(hdr_right)

	_update_btn = _button(hdr_right, "↻ v" + _version, func(): _start_update_check(true))
	_update_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_update_btn.add_theme_font_size_override("font_size", 14)
	_inputs.append(_update_btn)

	_badge_box = PanelContainer.new()
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = Color("102a36")
	b_style.border_color = CYAN
	b_style.set_border_width_all(2)
	b_style.set_corner_radius_all(4)
	b_style.set_content_margin_all(7)
	b_style.content_margin_left = 12
	b_style.content_margin_right = 12
	_badge_box.add_theme_stylebox_override("panel", b_style)
	hdr_right.add_child(_badge_box)
	_badge = _label(_badge_box, "", 13, CYAN)

	_lang_opt = OptionButton.new()
	for idx in LANG_ORDER.size():
		var code: String = LANG_ORDER[idx]
		_lang_opt.add_item(LANG_CODES_SHORT[code], idx)
	_lang_opt.select(maxi(LANG_ORDER.find(_lang), 0))
	_lang_opt.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < LANG_ORDER.size():
			_lang = LANG_ORDER[idx]
			_apply_language()
			_sync_controls())
	_lang_opt.size_flags_horizontal = Control.SIZE_SHRINK_END
	_lang_opt.add_theme_font_size_override("font_size", 14)
	hdr_right.add_child(_lang_opt)

	col.add_child(HSeparator.new())

	# Update notification banner (shown only when newer release exists)
	_update_banner = PanelContainer.new()
	var ub_style := StyleBoxFlat.new()
	ub_style.bg_color = Color("162b23")
	ub_style.border_color = GOLD
	ub_style.set_border_width_all(2)
	ub_style.set_corner_radius_all(6)
	ub_style.content_margin_left = 16
	ub_style.content_margin_right = 16
	ub_style.content_margin_top = 8
	ub_style.content_margin_bottom = 8
	_update_banner.add_theme_stylebox_override("panel", ub_style)
	_update_banner.visible = false
	col.add_child(_update_banner)
	var ub_row := HBoxContainer.new()
	ub_row.add_theme_constant_override("separation", 10)
	_update_banner.add_child(ub_row)
	_update_lbl = _label(ub_row, "", 15, GOLD)
	_update_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_apply_btn = _button(ub_row, "", _start_update)
	_update_apply_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_update_apply_btn.add_theme_font_size_override("font_size", 14)
	_update_notes_btn = _button(ub_row, "", func():
		var u := str(_update_info.get("release_url", GITHUB_RELEASES_WEB))
		OS.shell_open(u))
	_update_notes_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_update_notes_btn.add_theme_font_size_override("font_size", 14)
	_inputs.append_array([_update_apply_btn, _update_notes_btn])

	# Scrollable Cards Container so bottom actions & progress bar never clip
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var cards := VBoxContainer.new()
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation", 10)
	scroll.add_child(cards)

	# Card 1: Source Installation
	var src_card := _card(cards, compact)
	_src_card_title = _label(src_card, "", 14, GOLD)
	_chips_row = HBoxContainer.new()
	_chips_row.add_theme_constant_override("separation", 8)
	_chips_row.visible = false
	src_card.add_child(_chips_row)

	var src_row := HBoxContainer.new()
	src_row.add_theme_constant_override("separation", 10)
	src_card.add_child(src_row)
	_source = LineEdit.new()
	_source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source.add_theme_font_size_override("font_size", 16)
	_source.text_changed.connect(_on_source_changed)
	src_row.add_child(_source)
	_browse_btn = _button(src_row, "", func():
		_pick_action = "source"
		_picker.current_dir = _source.text if DirAccess.dir_exists_absolute(_source.text) else ""
		_picker.popup_centered_ratio(0.78))
	_browse_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_inputs.append_array([_source, _browse_btn])

	_src_valid_lbl = _label(src_card, "", 14, MUTED)
	_src_valid_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_saves_row = HBoxContainer.new()
	_saves_row.add_theme_constant_override("separation", 10)
	src_card.add_child(_saves_row)
	_import_saves_chk = CheckBox.new()
	_import_saves_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_saves_chk.add_theme_font_size_override("font_size", 14)
	_import_saves_chk.button_pressed = false
	_saves_row.add_child(_import_saves_chk)
	_import_saves_btn = _button(_saves_row, "", _on_import_saves_pressed)
	_import_saves_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_import_saves_btn.add_theme_font_size_override("font_size", 13)
	_inputs.append_array([_import_saves_chk, _import_saves_btn])

	_sep_target_chk = CheckBox.new()
	_sep_target_chk.add_theme_font_size_override("font_size", 14)
	_sep_target_chk.toggled.connect(func(on: bool):
		_target_row.visible = on
		_sync_controls())
	src_card.add_child(_sep_target_chk)
	_inputs.append(_sep_target_chk)

	_target_row = HBoxContainer.new()
	_target_row.add_theme_constant_override("separation", 10)
	_target_row.visible = false
	src_card.add_child(_target_row)
	_target = LineEdit.new()
	_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target.add_theme_font_size_override("font_size", 15)
	_target.text = OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME").path_join("Games/SWE1R-Godot")
	_target_row.add_child(_target)
	_target_browse = _button(_target_row, "...", func():
		_pick_action = "target"
		_picker.popup_centered_ratio(0.78))
	_target_browse.size_flags_horizontal = Control.SIZE_SHRINK_END
	_inputs.append_array([_target, _target_browse])

	# Card 2: Optional Community HD Packs
	var hd_card := _card(cards, compact)
	_hd_card_title = _label(hd_card, "", 14, GOLD)

	var hd_row1 := HBoxContainer.new()
	hd_row1.add_theme_constant_override("separation", 10)
	hd_card.add_child(hd_row1)
	_hd_pods_chk = CheckBox.new()
	_hd_pods_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hd_pods_chk.add_theme_font_size_override("font_size", 16)
	_hd_pods_chk.button_pressed = false
	_hd_pods_chk.toggled.connect(func(_v: bool): _sync_controls())
	hd_row1.add_child(_hd_pods_chk)

	_hd_pods_opt = OptionButton.new()
	_hd_pods_opt.add_theme_font_size_override("font_size", 14)
	_hd_pods_opt.add_item("Full (~6.4 MB)", 0)
	_hd_pods_opt.add_item("Lite (Lower poly)", 1)
	_hd_pods_opt.item_selected.connect(func(_idx: int): _sync_controls())
	hd_row1.add_child(_hd_pods_opt)

	_hd_fonts_chk = CheckBox.new()
	_hd_fonts_chk.add_theme_font_size_override("font_size", 16)
	_hd_fonts_chk.button_pressed = false
	_hd_fonts_chk.toggled.connect(func(_v: bool): _sync_controls())
	hd_card.add_child(_hd_fonts_chk)
	_inputs.append_array([_hd_pods_chk, _hd_pods_opt, _hd_fonts_chk])

	_hd_note = _label(hd_card, "", 13, MUTED)
	_hd_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Card 3: Languages & Manual Localization Pack Import
	var loc_card := _card(cards, compact)
	_loc_card_title = _label(loc_card, "", 14, GOLD)
	var loc_row := HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 10)
	loc_card.add_child(loc_row)
	_loc_lang_lbl = _label(loc_row, "", 15, Color("d2e0df"))
	_loc_lang_opt = OptionButton.new()
	_loc_lang_opt.add_theme_font_size_override("font_size", 14)
	for i in PACK_LANG_ORDER.size():
		var code: String = PACK_LANG_ORDER[i]
		_loc_lang_opt.add_item(PACK_LANG_LABELS[code], i)
	_loc_lang_opt.select(0)
	_loc_lang_opt.item_selected.connect(func(_idx: int): _sync_controls())
	loc_row.add_child(_loc_lang_opt)
	var loc_spacer := Control.new()
	loc_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	loc_row.add_child(loc_spacer)
	_loc_dir_btn = _button(loc_row, "", func():
		if _pid >= 0 or not _check_install_ready_for_pack(): return
		_pick_action = "loc_dir"
		_picker.current_dir = _source.text if DirAccess.dir_exists_absolute(_source.text) else ""
		_picker.popup_centered_ratio(0.78))
	_loc_dir_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_loc_dir_btn.add_theme_font_size_override("font_size", 13)
	_loc_zip_btn = _button(loc_row, "", func():
		if _pid >= 0 or not _check_install_ready_for_pack(): return
		_zip_picker.popup_centered_ratio(0.78))
	_loc_zip_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_loc_zip_btn.add_theme_font_size_override("font_size", 13)
	_loc_remove_btn = _button(loc_row, "", _on_remove_lang_pressed)
	_loc_remove_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_loc_remove_btn.add_theme_font_size_override("font_size", 13)
	_inputs.append_array([_loc_lang_opt, _loc_dir_btn, _loc_zip_btn, _loc_remove_btn])
	_loc_note = _label(loc_card, "", 13, MUTED)
	_loc_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	if _show_steam_card():
		# Card 4: Steam Deck / Gaming Mode Non-Steam Shortcut (Linux & Steam Deck)
		var steam_card := _card(cards, true)
		_steam_card_title = _label(steam_card, "", 14, GOLD)
		var steam_row := HBoxContainer.new()
		steam_row.add_theme_constant_override("separation", 10)
		steam_card.add_child(steam_row)
		_steam_shortcut_chk = CheckBox.new()
		_steam_shortcut_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_steam_shortcut_chk.add_theme_font_size_override("font_size", 14)
		_steam_shortcut_chk.button_pressed = _deck
		steam_row.add_child(_steam_shortcut_chk)
		_steam_shortcut_btn = _button(steam_row, "", _on_add_steam_pressed)
		_steam_shortcut_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_steam_shortcut_btn.add_theme_font_size_override("font_size", 13)
		_inputs.append_array([_steam_shortcut_chk, _steam_shortcut_btn])
		_steam_note = _label(steam_card, "", 13, MUTED)
		_steam_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Per-cutscene sub-progress (hidden unless converting cutscenes)
	_sub_box = VBoxContainer.new()
	_sub_box.add_theme_constant_override("separation", 4)
	_sub_box.visible = false
	col.add_child(_sub_box)
	_sub_lbl = _label(_sub_box, "", 13, GOLD)
	_sub_bar = ProgressBar.new()
	_sub_bar.custom_minimum_size.y = 8
	_sub_bar.show_percentage = false
	var sub_fill := StyleBoxFlat.new()
	sub_fill.bg_color = GOLD
	sub_fill.set_corner_radius_all(3)
	_sub_bar.add_theme_stylebox_override("fill", sub_fill)
	_sub_box.add_child(_sub_bar)

	# Progress & Status
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 12
	_bar.show_percentage = false
	col.add_child(_bar)

	_status = _label(col, "", 15, CYAN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 26

	# Action Row
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	col.add_child(actions)
	_install = _button(actions, "", _start)
	_play = _button(actions, "", _launch)
	_quit = _button(actions, "", func():
		if _pid < 0: get_tree().quit())
	_quit.size_flags_horizontal = Control.SIZE_SHRINK_END
	_quit.custom_minimum_size.x = 140

	var play_norm := StyleBoxFlat.new()
	play_norm.bg_color = Color("163b2d")
	play_norm.border_color = GREEN
	play_norm.set_border_width_all(2)
	play_norm.set_corner_radius_all(4)
	play_norm.content_margin_left = 18
	play_norm.content_margin_right = 18
	play_norm.content_margin_top = 10
	play_norm.content_margin_bottom = 10
	var play_hov := play_norm.duplicate()
	play_hov.bg_color = Color("215641")
	play_hov.border_color = GOLD
	_play.add_theme_stylebox_override("normal", play_norm)
	_play.add_theme_stylebox_override("hover", play_hov)
	_play.add_theme_stylebox_override("focus", play_hov)
	_play.add_theme_color_override("font_color", GREEN)


func _card(parent: Node, compact := false) -> VBoxContainer:
	var panel := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = CARD_BG
	st.border_color = CARD_BORDER
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.content_margin_left = 18
	st.content_margin_right = 18
	st.content_margin_top = 9 if compact else 13
	st.content_margin_bottom = 9 if compact else 13
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6 if compact else 8)
	panel.add_child(inner)
	return inner


func _label(parent: Node, text: String, font_size: int, color := Color("d2e0df")) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	parent.add_child(result)
	return result


func _button(parent: Node, text: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = text
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.pressed.connect(action)
	parent.add_child(result)
	return result


func _apply_language() -> void:
	_title_sub.text = _t("sub") + ("  ·  STEAM DECK" if _deck else "")
	_src_card_title.text = _t("src_title")
	_source.placeholder_text = _t("src_ph")
	_browse_btn.text = _t("browse")
	_import_saves_btn.text = _t("saves_btn")
	_sep_target_chk.text = _t("sep_target")
	_target.placeholder_text = _t("target_ph")
	_hd_card_title.text = _t("hd_title")
	_hd_pods_chk.text = _t("hd_pods")
	_hd_pods_opt.set_item_text(0, _t("hd_full"))
	_hd_pods_opt.set_item_text(1, _t("hd_lite"))
	_hd_fonts_chk.text = _t("hd_fonts")
	_hd_note.text = _t("hd_note")
	_loc_card_title.text = _t("loc_title")
	_loc_lang_lbl.text = _t("loc_lang")
	_loc_dir_btn.text = _t("loc_dir")
	_loc_zip_btn.text = _t("loc_zip")
	_loc_remove_btn.text = _t("loc_remove")
	_update_apply_btn.text = _t("upd_btn_apply")
	_update_notes_btn.text = _t("upd_btn_notes")
	if _steam_card_title:
		_steam_card_title.text = _t("steam_title")
		_steam_shortcut_chk.text = _t("steam_chk")
	_play.text = _t("btn_play")
	_quit.text = _t("btn_quit")
	var lidx := LANG_ORDER.find(_lang)
	if lidx >= 0 and _lang_opt.selected != lidx:
		_lang_opt.select(lidx)
	_refresh_update_banner()
	_update_source_label()
	_update_status_summary()
	_apply_window_icon()
	_apply_window_title()


func _apply_window_title() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_title(str(ProjectSettings.get_setting("application/config/name", "SWE1R-Godot · Launcher & Patcher")))


func _apply_window_icon() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var base := _active_target() if not _root.is_empty() else ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\").get_base_dir()
	var game_ico := base.path_join("game/data/application.ico")
	var game_png := base.path_join("game/data/application.png")
	if OS.get_name() == "Windows":
		var ico_path := game_ico if FileAccess.file_exists(game_ico) else "res://icon.ico"
		if FileAccess.file_exists(ico_path):
			DisplayServer.set_native_icon(ico_path)
	var png_path := game_png if FileAccess.file_exists(game_png) else "res://icon.png"
	var img: Image = null
	if png_path == "res://icon.png":
		var tex := load("res://icon.png") as Texture2D
		if tex != null:
			img = tex.get_image()
	if (img == null or img.is_empty()) and FileAccess.file_exists(png_path):
		var loaded := Image.load_from_file(png_path)
		if loaded != null and not loaded.is_empty():
			img = loaded
	if img != null and not img.is_empty():
		DisplayServer.set_icon(img)


func _active_target() -> String:
	if _sep_target_chk and _sep_target_chk.button_pressed and not _target.text.strip_edges().is_empty():
		return _target.text.strip_edges()
	return _root


func _refresh_install_status() -> void:
	if not FileAccess.file_exists(_python):
		return
	var output: Array = []
	var tgt := _active_target()
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "status", "--target", tgt]), output) == 0:
		var parsed = JSON.parse_string("".join(output))
		if parsed is Dictionary:
			_status_state = parsed
			var installed := bool(_status_state.get("installed", false))
			if installed and _source.text.strip_edges().is_empty() and not str(_status_state.get("source", "")).is_empty():
				_source.text = str(_status_state.get("source", ""))
			var cur_pods := str(_status_state.get("hd_pods", "none"))
			_hd_pods_chk.set_pressed_no_signal(cur_pods in ["full", "lite"])
			_hd_pods_opt.select(1 if cur_pods == "lite" else 0)
			_hd_fonts_chk.set_pressed_no_signal(bool(_status_state.get("hd_fonts", false)))
			if bool(_status_state.get("godot_ready", false)):
				_bar.value = 100
				_done = true
	_update_status_summary()
	_apply_window_icon()


func _scan() -> void:
	for c in _chips_row.get_children():
		c.queue_free()
	_chips_row.visible = false
	var output: Array = []
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "scan"]), output) != 0:
		return
	var sources = JSON.parse_string("".join(output))
	if not sources is Array or sources.is_empty():
		return
	_label(_chips_row, _t("detected"), 13, MUTED)
	var picked := ""
	for source: Dictionary in sources:
		var p := str(source.get("path", ""))
		var ed := str(source.get("edition", "pc")).to_upper()
		var ok := bool(source.get("supported", false))
		var chip := _button(_chips_row, "%s (%s)" % [ed, "OK" if ok else "!"], func():
			_source.text = p
			_validate_source_now())
		chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		chip.add_theme_font_size_override("font_size", 13)
		_inputs.append(chip)
		if picked.is_empty() and ok:
			picked = p
	_chips_row.visible = true
	if _source.text.is_empty() and not picked.is_empty():
		_source.text = picked
	if not _source.text.is_empty():
		_validate_source_now()


func _on_source_changed(_new_text: String) -> void:
	if _check_timer:
		_check_timer.start()


func _validate_source_now() -> void:
	var p := _source.text.strip_edges()
	if p.is_empty() or not FileAccess.file_exists(_python):
		_source_info = {"supported": false, "assets_ready": false, "edition": "", "missing": []}
		_update_source_label()
		_sync_controls()
		return
	var output: Array = []
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "check", "--source", p]), output) == 0:
		var parsed = JSON.parse_string("".join(output))
		if parsed is Dictionary:
			_source_info = parsed
			if bool(_source_info.get("saves", {}).get("found", false)):
				_import_saves_chk.set_pressed_no_signal(true)
	_update_source_label()
	_sync_controls()


func _update_source_label() -> void:
	var p := _source.text.strip_edges()
	var saves: Dictionary = _source_info.get("saves", {})
	if bool(saves.get("found", false)):
		var names: Array = []
		for prof: Variant in saves.get("profiles", []):
			if prof is Dictionary and not str(prof.get("name", "")).is_empty():
				names.append(str(prof.get("name", "")))
		var desc := ", ".join(names) if not names.is_empty() else "tgfd.dat"
		if bool(saves.get("has_tgfd", false)) and not names.is_empty():
			desc += " + " + _t("records")
		_import_saves_chk.text = _t("saves_found") % desc
	else:
		_import_saves_chk.text = _t("saves_default")

	if p.is_empty():
		_src_valid_lbl.text = _t("src_checking")
		_src_valid_lbl.add_theme_color_override("font_color", MUTED)
		return
	if bool(_source_info.get("supported", false)):
		var ed := str(_source_info.get("edition", "PC")).to_upper()
		_src_valid_lbl.text = _t("src_ok") % ed
		_src_valid_lbl.add_theme_color_override("font_color", GREEN)
	elif bool(_source_info.get("assets_ready", false)):
		var ed := str(_source_info.get("edition", "unknown"))
		_src_valid_lbl.text = _t("src_missing_exe") % ed
		_src_valid_lbl.add_theme_color_override("font_color", AMBER)
	else:
		var miss: Array = _source_info.get("missing", [])
		_src_valid_lbl.text = _t("src_incomplete") % (", ".join(miss) if not miss.is_empty() else "SWEP1RCR.EXE / data")
		_src_valid_lbl.add_theme_color_override("font_color", AMBER)


func _selected_hd_pods() -> String:
	if not _hd_pods_chk.button_pressed:
		return "none"
	return "lite" if _hd_pods_opt.selected == 1 else "full"


func _is_hd_only_delta() -> bool:
	if not bool(_status_state.get("installed", false)) or _sep_target_chk.button_pressed:
		return false
	return (_selected_hd_pods() != str(_status_state.get("hd_pods", "none"))) or (_hd_fonts_chk.button_pressed != bool(_status_state.get("hd_fonts", false)))


func _selected_pack_lang() -> String:
	var idx := clampi(_loc_lang_opt.selected, 0, PACK_LANG_ORDER.size() - 1)
	return PACK_LANG_ORDER[idx]


func _update_status_summary() -> void:
	var ready := bool(_status_state.get("installed", false)) and bool(_status_state.get("godot_ready", false))
	_badge.text = _t("ready_badge") if ready else _t("setup_badge")
	_badge.add_theme_color_override("font_color", GREEN if ready else GOLD)
	var b_style := _badge_box.get_theme_stylebox("panel") as StyleBoxFlat
	if b_style:
		b_style.border_color = GREEN if ready else CYAN

	var packs: Dictionary = _status_state.get("language_packs", {})
	var pack_parts: Array[String] = []
	for code: String in PACK_LANG_ORDER:
		if not packs.has(code):
			continue
		var info: Dictionary = packs[code]
		var bits: Array[String] = []
		if bool(info.get("texts", false)):
			bits.append("text")
		if int(info.get("sounds", 0)) > 0:
			bits.append("%d wav" % int(info.get("sounds", 0)))
		if int(info.get("videos", 0)) > 0:
			bits.append("%d vid" % int(info.get("videos", 0)))
		if not bits.is_empty():
			pack_parts.append("%s (%s)" % [code.to_upper(), ", ".join(bits)])
	if pack_parts.is_empty():
		_loc_note.text = _t("loc_note_idle")
		_loc_note.add_theme_color_override("font_color", MUTED)
	else:
		_loc_note.text = _t("loc_note_installed") % " · ".join(pack_parts)
		_loc_note.add_theme_color_override("font_color", GREEN)

	if _steam_shortcut_btn:
		var sc: Dictionary = _status_state.get("steam_shortcut", {})
		var sc_ok := bool(sc.get("installed", false))
		_steam_shortcut_btn.text = _t("steam_btn_upd") if sc_ok else _t("steam_btn_add")
		_steam_note.text = _t("steam_note_ok") if sc_ok else _t("steam_note_idle")
		_steam_note.add_theme_color_override("font_color", GREEN if sc_ok else MUTED)

	if _pid < 0 and _last_progress.is_empty():
		if not _startup_notice.is_empty():
			_status.text = _startup_notice
			_status.add_theme_color_override("font_color", AMBER if _startup_notice_err else GREEN)
		elif ready:
			var ed := str(_status_state.get("edition", "PC")).to_upper()
			var hp := str(_status_state.get("hd_pods", "none"))
			var hp_str := _t("off") if hp == "none" else hp.capitalize()
			var hf_str := _t("on") if bool(_status_state.get("hd_fonts", false)) else _t("off")
			_status.text = _t("status_ready_tpl") % [ed, hp_str, hf_str, int(_status_state.get("movies", 0))]
			_status.add_theme_color_override("font_color", GREEN)
		else:
			_status.text = _t("status_idle")
			_status.add_theme_color_override("font_color", CYAN)


func _sync_controls() -> void:
	var busy := _pid >= 0
	_hd_pods_opt.disabled = busy or not _hd_pods_chk.button_pressed
	if busy:
		return
	var ready := bool(_status_state.get("installed", false)) and bool(_status_state.get("godot_ready", false))
	_play.disabled = not (ready or _done)
	var packs: Dictionary = _status_state.get("language_packs", {})
	_loc_remove_btn.disabled = not packs.has(_selected_pack_lang())
	if _steam_shortcut_btn:
		_steam_shortcut_btn.disabled = not (ready or _done)
	if _is_hd_only_delta():
		_install.text = _t("btn_hd")
	elif ready:
		_install.text = _t("btn_repatch")
	else:
		_install.text = _t("btn_patch")
	_update_status_summary()
	_apply_window_icon()


# --- Updater ---

static func _parse_ver(raw: String) -> Array[int]:
	var cleaned := raw.strip_edges().trim_prefix("v").trim_prefix("V")
	var core := cleaned.split("-", false)[0] if not cleaned.is_empty() else "0.0.0"
	var parts := core.split(".")
	var nums: Array[int] = []
	for p in parts:
		nums.append(int(p) if p.is_valid_int() else 0)
	while nums.size() < 3:
		nums.append(0)
	return nums


static func _is_newer_ver(latest: String, current: String) -> bool:
	var a := _parse_ver(latest)
	var b := _parse_ver(current)
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return a[i] > b[i]
	return false


func _start_update_check(manual: bool) -> void:
	if _update_checking or not _http:
		return
	_update_checking = true
	_http.set_meta("manual", manual)
	if manual:
		_status.text = _t("upd_checking")
		_status.add_theme_color_override("font_color", CYAN)
	var err := _http.request(GITHUB_RELEASES_API, PackedStringArray([
		"User-Agent: swe1r-godot-launcher",
		"Accept: application/vnd.github+json",
	]))
	if err != OK:
		_update_checking = false
		if manual:
			_status.text = _t("upd_check_err") % ("HTTPRequest %d" % err)
			_status.add_theme_color_override("font_color", AMBER)


func _on_update_http_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var manual := bool(_http.get_meta("manual", false))
	_update_checking = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if manual:
			_status.text = _t("upd_check_err") % ("HTTP %d" % code if code > 0 else "network")
			_status.add_theme_color_override("font_color", AMBER)
		return
	var release = JSON.parse_string(body.get_string_from_utf8())
	if not release is Dictionary:
		return
	var tag := str(release.get("tag_name", release.get("name", ""))).strip_edges()
	var latest := tag.trim_prefix("v").trim_prefix("V")
	var suffix := "-win64.zip" if OS.get_name() == "Windows" else "-linux-x86_64.tar.gz"
	var picked := {}
	for asset_v in release.get("assets", []):
		if asset_v is Dictionary and str(asset_v.get("name", "")).to_lower().ends_with(suffix):
			picked = asset_v
			break
	var digest := str(picked.get("digest", ""))
	var sha := ""
	if digest.to_lower().begins_with("sha256:"):
		sha = digest.substr(7).strip_edges().to_lower()
	var avail := (not picked.is_empty()) and _is_newer_ver(latest, _version)
	_update_info = {
		"ok": true,
		"current": _version,
		"latest": latest,
		"update_available": avail,
		"asset_name": str(picked.get("name", "")),
		"asset_url": str(picked.get("browser_download_url", "")),
		"asset_size": int(picked.get("size", 0)),
		"asset_sha256": sha,
		"release_url": str(release.get("html_url", GITHUB_RELEASES_WEB)),
	}
	_refresh_update_banner()
	if manual and not avail:
		_status.text = _t("upd_uptodate") % _version
		_status.add_theme_color_override("font_color", GREEN)


func _refresh_update_banner() -> void:
	var avail := bool(_update_info.get("update_available", false))
	_update_banner.visible = avail
	if avail:
		var latest := str(_update_info.get("latest", ""))
		var bytes := int(_update_info.get("asset_size", 0))
		var size_str := "%.1f MiB" % (bytes / 1048576.0) if bytes > 0 else ""
		_update_lbl.text = _t("upd_available_tpl") % [_version, latest, size_str]
		_update_btn.text = "⬆ v" + latest
		_update_btn.add_theme_color_override("font_color", GREEN)
	else:
		_update_btn.text = "↻ v" + _version
		_update_btn.add_theme_color_override("font_color", GOLD)


func _start_update() -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	if DirAccess.dir_exists_absolute(_root.path_join(".git")):
		_status.text = _t("upd_git_warn")
		_status.add_theme_color_override("font_color", AMBER)
		return
	var url := str(_update_info.get("asset_url", ""))
	var latest := str(_update_info.get("latest", ""))
	var sha := str(_update_info.get("asset_sha256", ""))
	if url.is_empty():
		return
	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d-update.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/updater.py"),
		"stage", "--target", _root, "--url", url, "--version", latest, "--progress", _progress_path])
	if not sha.is_empty():
		args.append_array(["--sha256", sha])
	_spawn_tool("update", args, _t("upd_downloading") % latest, 3.0)


# --- Patching, Localization Packs, Saves, Steam ---

func _check_install_ready_for_pack() -> bool:
	var tgt := _active_target()
	if not FileAccess.file_exists(tgt.path_join("game/data/setup.json")):
		_status.text = _t("loc_need_install")
		_status.add_theme_color_override("font_color", AMBER)
		return false
	return true


func _run_import_lang(src_path: String) -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	if not _check_install_ready_for_pack():
		return
	var code := _selected_pack_lang()
	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d-lang.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"import-lang", "--lang", code, "--source", src_path, "--target", _active_target(), "--progress", _progress_path])
	_spawn_tool("lang", args, _t("loc_starting") % code.to_upper(), 10.0)


func _on_remove_lang_pressed() -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	var code := _selected_pack_lang()
	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d-langrm.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"remove-lang", "--lang", code, "--target", _active_target(), "--progress", _progress_path])
	_spawn_tool("lang", args, _t("loc_removing") % code.to_upper(), 30.0)


func _start() -> void:
	var src := _source.text.strip_edges()
	var hd_only := _is_hd_only_delta()
	if not hd_only and (src.is_empty() or not bool(_source_info.get("supported", false))):
		_status.text = _t("status_need_src")
		_status.add_theme_color_override("font_color", AMBER)
		return
	if _sep_target_chk.button_pressed and _target.text.strip_edges().is_empty():
		_status.text = _t("status_need_tgt")
		_status.add_theme_color_override("font_color", AMBER)
		return

	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py")])
	var mode := ""
	var start_msg := ""
	if hd_only:
		mode = "hd"
		args.append_array(["hd-update", "--target", _root, "--hd-pods", _selected_hd_pods(), "--progress", _progress_path])
		if _hd_fonts_chk.button_pressed:
			args.append("--hd-fonts")
		if _selected_hd_pods() != "none" and not src.is_empty():
			args.append_array(["--source", src])
		start_msg = _t("status_starting_hd")
	else:
		mode = "install"
		args.append_array(["install", "--source", src, "--godot", OS.get_executable_path(), "--hd-pods", _selected_hd_pods(), "--progress", _progress_path])
		if _sep_target_chk.button_pressed:
			args.append_array(["--target", _target.text.strip_edges()])
		else:
			args.append("--in-place")
		if _hd_fonts_chk.button_pressed:
			args.append("--hd-fonts")
		if _import_saves_chk.button_pressed:
			args.append("--import-saves")
		if _deck:
			args.append("--steam-deck")
		if _show_steam_card() and _steam_shortcut_chk and _steam_shortcut_chk.button_pressed:
			args.append_array(["--add-steam-shortcut", "--close-steam"])
		start_msg = _t("status_starting")

	_spawn_tool(mode, args, start_msg, 2.0)


func _spawn_tool(mode: String, args: PackedStringArray, start_msg: String, initial_pct := 15.0) -> void:
	_last_progress = ""
	_staged = false
	_staged_plan = ""
	_staged_finisher = ""
	_busy_mode = mode
	_status.text = start_msg
	_status.add_theme_color_override("font_color", CYAN)
	_pid = OS.create_process(_python, args, false)
	if _pid < 0:
		_status.text = _t("status_failed")
		_status.add_theme_color_override("font_color", AMBER)
		return
	_done = false
	_bar.value = initial_pct
	_sub_bar.value = 0.0
	_sub_box.visible = false
	_play.disabled = true
	_install.disabled = true
	for item in _inputs:
		if item is LineEdit: item.editable = false
		if item is BaseButton: (item as BaseButton).disabled = true


func _process(_dt: float) -> void:
	_frames += 1
	if _shot and _frames == 25:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_path)
		get_tree().quit()
		return
	if _pid < 0:
		return
	if FileAccess.file_exists(_progress_path):
		var progress := FileAccess.get_file_as_string(_progress_path)
		if progress != _last_progress:
			_last_progress = progress
			var last_event := {}
			for line in progress.split("\n", false):
				var event = JSON.parse_string(line)
				if not event is Dictionary: continue
				last_event = event
				_status.text = str(event.get("message", ""))
				_bar.value = float(event.get("percent", 0))
				var phase := str(event.get("phase", ""))
				if phase == "error":
					_status.add_theme_color_override("font_color", AMBER)
				else:
					_status.add_theme_color_override("font_color", GREEN if phase in ["done", "staged"] else CYAN)
				if phase == "staged":
					_staged = true
					_staged_plan = str(event.get("plan", ""))
					_staged_finisher = str(event.get("finisher", ""))
				_done = phase == "done"
			if not last_event.is_empty():
				var ctotal := int(last_event.get("clip_total", 0))
				var cphase := str(last_event.get("phase", ""))
				if ctotal > 0 and cphase in ["movies", "lang"]:
					var cidx := int(last_event.get("clip_index", 0))
					var cname := str(last_event.get("clip_name", ""))
					var cpct := int(last_event.get("clip_percent", 0))
					_sub_box.visible = true
					_sub_lbl.text = _t("clip_progress_tpl") % [cidx, ctotal, cname, cpct]
					_sub_bar.value = float(cpct)
				else:
					_sub_box.visible = false
	if not OS.is_process_running(_pid):
		_pid = -1
		_sub_box.visible = false
		_sub_bar.value = 0.0
		if _staged and not _staged_plan.is_empty() and FileAccess.file_exists(_staged_finisher):
			OS.create_process(_python, PackedStringArray(["-I", _staged_finisher, "apply",
				"--plan", _staged_plan, "--wait-pid", str(OS.get_process_id())]), false)
			get_tree().quit()
			return
		_install.disabled = false
		for item in _inputs:
			if item is LineEdit: item.editable = true
			if item is BaseButton: (item as BaseButton).disabled = false
		if not _done and _last_progress.is_empty():
			_status.text = _t("status_failed")
			_status.add_theme_color_override("font_color", AMBER)
		_refresh_install_status()
		_sync_controls()


func _on_dir_selected(p: String) -> void:
	match _pick_action:
		"saves":
			_run_import_saves(p)
		"source":
			_source.text = p
			_on_source_changed(p)
		"target":
			_target.text = p
		"loc_dir":
			_run_import_lang(p)


func _on_import_saves_pressed() -> void:
	var saves: Dictionary = _source_info.get("saves", {})
	if bool(saves.get("found", false)) and not _source.text.strip_edges().is_empty():
		_run_import_saves(_source.text.strip_edges())
		return
	_pick_action = "saves"
	_picker.current_dir = _source.text if DirAccess.dir_exists_absolute(_source.text) else ""
	_picker.popup_centered_ratio(0.78)


func _run_import_saves(folder: String) -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d-saves.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"import-saves", "--source", folder, "--progress", _progress_path])
	_spawn_tool("saves", args, _t("saves_default"), 15.0)


func _on_add_steam_pressed() -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	_startup_notice = ""
	_progress_path = _root.path_join("installer-logs/progress-%d-steam.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"steam-shortcut", "--target", _active_target(), "--godot", OS.get_executable_path(), "--close-steam", "--progress", _progress_path])
	_spawn_tool("steam", args, _t("steam_starting"), 20.0)


func _launch() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_launch_ms < 1500:
		return
	_last_launch_ms = now
	var tgt := _active_target()
	if OS.get_name() == "Windows":
		var exe := tgt.path_join("SWE1R-Godot.exe")
		if FileAccess.file_exists(exe):
			OS.create_process(exe, PackedStringArray(["--play"]), false)
			return
		var bat := tgt.path_join("Play.bat")
		if not FileAccess.file_exists(bat):
			bat = tgt.path_join("Spielen.bat")
		if FileAccess.file_exists(bat):
			OS.create_process("cmd.exe", PackedStringArray(["/c", bat]), false)
			return
		var game_exe := tgt.path_join("engine/game.exe")
		var game_pck := tgt.path_join("engine/game.pck")
		if FileAccess.file_exists(game_exe) and FileAccess.file_exists(game_pck):
			OS.create_process(game_exe, PackedStringArray(["--", "--data-dir=" + tgt.path_join("game/data")]), false)
		else:
			OS.create_process(OS.get_executable_path(), PackedStringArray(["--path", tgt.path_join("game")]), false)
	else:
		var lin_bin := tgt.path_join("SWE1R-Godot")
		if FileAccess.file_exists(lin_bin):
			OS.create_process(lin_bin, PackedStringArray(["--play"]), false)
			return
		var sh := tgt.path_join("Play.sh")
		if not FileAccess.file_exists(sh):
			sh = tgt.path_join("Spielen.sh")
		if FileAccess.file_exists(sh):
			OS.create_process("bash", PackedStringArray([sh]), false)
		else:
			var game_bin := tgt.path_join("engine/game")
			var game_pck := tgt.path_join("engine/game.pck")
			if FileAccess.file_exists(game_bin) and FileAccess.file_exists(game_pck):
				var args := PackedStringArray(["--", "--data-dir=" + tgt.path_join("game/data")])
				if _deck:
					args.append("--steam-deck")
				OS.create_process(game_bin, args, false)
			else:
				var args := PackedStringArray(["--path", tgt.path_join("game")])
				if _deck:
					args.append_array(["--", "--steam-deck"])
				OS.create_process(OS.get_executable_path(), args, false)


static func _blend_art_pixel(img: Image, x: int, y: int, src: Color) -> void:
	if src.a <= 0.001:
		return
	var dst := img.get_pixel(x, y)
	var out_a := src.a + dst.a * (1.0 - src.a)
	if out_a <= 0.0001:
		img.set_pixel(x, y, Color(0, 0, 0, 0))
		return
	var out_rgb := (Vector3(src.r, src.g, src.b) * src.a + Vector3(dst.r, dst.g, dst.b) * dst.a * (1.0 - src.a)) / out_a
	img.set_pixel(x, y, Color(out_rgb.x, out_rgb.y, out_rgb.z, out_a))


static func _run_compose_artwork(args: PackedStringArray) -> bool:
	var src_path := ""
	var badge_path := ""
	var out_path := ""
	var corner := "bl"
	var frac := 0.16
	var margin := 22
	var max_w := 0
	var max_h := 0
	for a: String in args:
		if a.begins_with("--src="): src_path = a.trim_prefix("--src=")
		elif a.begins_with("--badge="): badge_path = a.trim_prefix("--badge=")
		elif a.begins_with("--out="): out_path = a.trim_prefix("--out=")
		elif a.begins_with("--corner="): corner = a.trim_prefix("--corner=").to_lower()
		elif a.begins_with("--frac="): frac = float(a.trim_prefix("--frac="))
		elif a.begins_with("--margin="): margin = int(a.trim_prefix("--margin="))
		elif a.begins_with("--max-w="): max_w = int(a.trim_prefix("--max-w="))
		elif a.begins_with("--max-h="): max_h = int(a.trim_prefix("--max-h="))
	if src_path.is_empty() or badge_path.is_empty() or out_path.is_empty():
		return false
	var canvas := Image.load_from_file(src_path)
	if canvas == null or canvas.is_empty():
		return false
	canvas.convert(Image.FORMAT_RGBA8)
	if max_w > 0 and max_h > 0 and (canvas.get_width() > max_w or canvas.get_height() > max_h):
		canvas.resize(max_w, max_h, Image.INTERPOLATE_LANCZOS)
	var badge := Image.load_from_file(badge_path)
	if badge == null or badge.is_empty():
		return false
	badge.convert(Image.FORMAT_RGBA8)
	var w := canvas.get_width()
	var h := canvas.get_height()
	var d := clampi(int(round(minf(float(w), float(h)) * frac)), 24, 192)
	var r := float(d) * 0.5
	var m := clampi(margin, 2, mini(w, h) / 4)
	var cx := float(m) + r
	var cy := float(h - m) - r
	match corner:
		"tl":
			cx = float(m) + r
			cy = float(m) + r
		"tr":
			cx = float(w - m) - r
			cy = float(m) + r
		"br":
			cx = float(w - m) - r
			cy = float(h - m) - r
		_:
			cx = float(m) + r
			cy = float(h - m) - r
	var border_w := clampf(float(d) * 0.048, 1.5, 4.5)
	var shadow_blur := clampf(float(d) * 0.08, 2.0, 9.0)
	var shadow_dy := clampf(float(d) * 0.04, 1.0, 4.0)
	var pad := int(ceil(r + shadow_blur + shadow_dy + 3.0))
	var x0 := maxi(0, int(floor(cx)) - pad)
	var x1 := mini(w - 1, int(ceil(cx)) + pad)
	var y0 := maxi(0, int(floor(cy)) - pad)
	var y1 := mini(h - 1, int(ceil(cy)) + pad)
	var fill_col := Color(0.035, 0.075, 0.13, 0.84)
	var ring_col := Color(0.32, 0.62, 0.86, 0.92)
	var sh_col := Color(0.0, 0.0, 0.0, 0.48)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var px := float(x) + 0.5
			var py := float(y) + 0.5
			var dist := Vector2(px - cx, py - cy).length()
			var sh_dist := Vector2(px - cx, py - (cy + shadow_dy)).length()
			if dist > r - 0.5 and sh_dist < r + shadow_blur:
				var st := clampf(1.0 - (sh_dist - r) / shadow_blur, 0.0, 1.0)
				_blend_art_pixel(canvas, x, y, Color(sh_col.r, sh_col.g, sh_col.b, sh_col.a * st * st))
			var outer_a := clampf((r + 0.75) - dist, 0.0, 1.0)
			if outer_a <= 0.0:
				continue
			var ring_t := clampf(dist - (r - border_w), 0.0, 1.0)
			var col := fill_col.lerp(ring_col, ring_t)
			col.a *= outer_a
			_blend_art_pixel(canvas, x, y, col)
	var logo_sz := maxi(16, int(round(float(d) * 0.76)))
	var scaled_badge := badge.duplicate() as Image
	scaled_badge.resize(logo_sz, logo_sz, Image.INTERPOLATE_LANCZOS)
	var dst_x := int(round(cx - float(logo_sz) * 0.5))
	var dst_y := int(round(cy - float(logo_sz) * 0.5))
	canvas.blend_rect(scaled_badge, Rect2i(0, 0, logo_sz, logo_sz), Vector2i(dst_x, dst_y))
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	return canvas.save_png(out_path) == OK


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("071019"))
	for i in 48:
		var point := Vector2(fmod(i * 257.13 + 81.0, size.x), fmod(i * 173.9 + 35.0, size.y))
		draw_circle(point, 1.0 if i % 3 else 1.8, Color(0.4, 0.65, 0.7, 0.22))
	draw_rect(Rect2(20, 16, size.x - 40, size.y - 32), Color("0d1a24"))
	draw_rect(Rect2(20, 16, size.x - 40, size.y - 32), CYAN.darkened(0.55), false, 2)
	draw_line(Vector2(36, 14), Vector2(size.x * 0.62, 14), GOLD, 4)
	draw_line(Vector2(size.x * 0.65, size.y - 14), Vector2(size.x - 36, size.y - 14), CYAN, 4)
