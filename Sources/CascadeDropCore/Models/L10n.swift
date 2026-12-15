import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case en
    case ja
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ko
    case de
    case fr
    case es

    public static func detect(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for raw in preferredLanguages {
            let lower = raw.lowercased()
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
                return .zhHant
            }
            if lower.hasPrefix("zh") { return .zhHans }
            if lower.hasPrefix("ko") { return .ko }
            if lower.hasPrefix("de") { return .de }
            if lower.hasPrefix("fr") { return .fr }
            if lower.hasPrefix("es") { return .es }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }

    public var localeIdentifier: String {
        switch self {
        case .en: return "en_US_POSIX"
        case .ja: return "ja_JP"
        case .zhHans: return "zh_Hans_CN"
        case .zhHant: return "zh_Hant_TW"
        case .ko: return "ko_KR"
        case .de: return "de_DE"
        case .fr: return "fr_FR"
        case .es: return "es_ES"
        }
    }
}

public enum L10n {
    public static var currentLanguage: AppLanguage {
        AppLanguage.detect()
    }

    public static var currentLocale: Locale {
        Locale(identifier: currentLanguage.localeIdentifier)
    }

    public static func string(_ key: String, language: AppLanguage? = nil) -> String {
        let lang = language ?? currentLanguage
        if let value = translations[lang]?[key] {
            return value
        }
        return translations[.en]?[key] ?? key
    }

    public static func format(_ key: String, language: AppLanguage? = nil, _ args: CVarArg...) -> String {
        let template = string(key, language: language)
        return String(format: template, locale: Locale(identifier: (language ?? currentLanguage).localeIdentifier), arguments: args)
    }

    private static let translations: [AppLanguage: [String: String]] = [
        .en: [
            "menu.enable": "Enable CascadeDrop",
            "menu.accessibility.granted": "Accessibility: Granted",
            "menu.accessibility.denied": "Accessibility: Not Granted (Open Settings)",
            "menu.fullDiskAccess.granted": "Full Disk Access: Granted",
            "menu.fullDiskAccess.denied": "Full Disk Access: Not Granted (Open Settings)",
            "menu.tutorial": "How to Use…",
            "menu.sandbox": "Open Sandbox (DEBUG)",
            "menu.quit": "Quit CascadeDrop",

            "panel.emptyFolder": "Empty Folder",
            "slot.now": "Now",

            "onboarding.accessibility": "Drag this icon into the list above",
            "onboarding.accessibility.step": "1/2  Drag this icon into the list above",
            "onboarding.fullDiskAccess": "Drag this icon into Full Disk Access",
            "onboarding.fullDiskAccess.step": "2/2  Drag this icon into Full Disk Access",
            "onboarding.accessibilityGrantedNext": "Accessibility granted! Next: Full Disk Access",
            "onboarding.allGranted": "All permissions granted!",
            "onboarding.quitAndReopen": "Turn ON, then press “Quit & Reopen”",
            "onboarding.quitAndReopenGranted": "Press “Quit & Reopen” to finish",
            "onboarding.relaunch": "Relaunch",

            "welcome.title": "You're All Set!",
            "welcome.subtitle": "CascadeDrop lives in your menu bar. Start using it in 3 simple steps.",
            "welcome.step1.title": "1. Hover a File Over Any Folder",
            "welcome.step1.desc": "Drag a file from the Desktop or Finder and pause briefly over a folder to open a translucent cascade menu.",
            "welcome.step2.title": "2. Glide Through Subfolders & Drop",
            "welcome.step2.desc": "Hover over subfolders to expand deeper levels in place, then release onto the blue drop slot at the top.",
            "welcome.step3.title": "3. Safe Moves & Instant Cancel",
            "welcome.step3.desc": "Duplicate filenames are auto-numbered instead of overwritten. Press Esc or drop outside to cancel anytime.",
            "welcome.startButton": "Get Started",

            "sandbox.hint": "Drag “Invoice December.pdf” over “Clients” → Juniper Studio → 2026 → Invoices and drop (Esc to cancel)",
            "sandbox.idle": "Idle (mock hierarchy — no real files are modified)",
            "sandbox.reset": "Reset",
            "sandbox.resetDone": "Reset complete — drag Invoice December.pdf onto Clients",
            "sandbox.dragging": "Dragging: Invoice December.pdf",
            "sandbox.moved": "Moved: %@  →  %@",
            "sandbox.cancelledEsc": "Cancelled (Esc)",
            "sandbox.cancelledOutside": "Cancelled (dropped outside panels)"
        ],
        .ja: [
            "menu.enable": "CascadeDrop を有効にする",
            "menu.accessibility.granted": "アクセシビリティ権限: 許可済み",
            "menu.accessibility.denied": "アクセシビリティ権限: 未許可（設定を開く）",
            "menu.fullDiskAccess.granted": "フルディスクアクセス: 許可済み",
            "menu.fullDiskAccess.denied": "フルディスクアクセス: 未許可（設定を開く）",
            "menu.tutorial": "使い方を見る",
            "menu.sandbox": "Sandbox を開く (DEBUG)",
            "menu.quit": "CascadeDrop を終了",

            "panel.emptyFolder": "空のフォルダ",
            "slot.now": "今",

            "onboarding.accessibility": "このアイコンを上のリストへドラッグ",
            "onboarding.accessibility.step": "1/2  このアイコンを上のリストへドラッグ",
            "onboarding.fullDiskAccess": "フルディスクアクセスの一覧へドラッグ",
            "onboarding.fullDiskAccess.step": "2/2  フルディスクアクセスへドラッグ",
            "onboarding.accessibilityGrantedNext": "許可されました！次はフルディスクアクセス",
            "onboarding.allGranted": "すべての権限が有効になりました！",
            "onboarding.quitAndReopen": "ONにして「終了して再度開く」を押してください",
            "onboarding.quitAndReopenGranted": "「終了して再度開く」を押してください",
            "onboarding.relaunch": "再起動",

            "welcome.title": "使う準備が整いました！",
            "welcome.subtitle": "CascadeDrop はメニューバーに常駐しています。3ステップですぐに使えます。",
            "welcome.step1.title": "1. ファイルをフォルダ上でホバー",
            "welcome.step1.desc": "デスクトップや Finder のファイルをドラッグしたままフォルダ上で一瞬止めると、半透明の階層メニューが開きます。",
            "welcome.step2.title": "2. サブフォルダを辿ってドロップ",
            "welcome.step2.desc": "フォルダ行にカーソルを合わせるだけで深い階層へ連続展開。最上部の青い枠にドロップすると実ファイルが移動します。",
            "welcome.step3.title": "3. 上書き防止＆いつでもキャンセル",
            "welcome.step3.desc": "同名ファイルは連番リネームで安全に移動。Esc キーまたはパネル外でのドロップでいつでもキャンセルできます。",
            "welcome.startButton": "使い始める",

            "sandbox.hint": "「Invoice December.pdf」をドラッグして「Clients」フォルダ上でホバー → Juniper Studio → 2026 → Invoices へドロップ（Escでキャンセル）",
            "sandbox.idle": "待機中（モック階層・実ファイル変更なし）",
            "sandbox.reset": "リセット",
            "sandbox.resetDone": "リセット完了 — Invoice December.pdf を Clients へドラッグしてください",
            "sandbox.dragging": "ドラッグ中: Invoice December.pdf",
            "sandbox.moved": "移動完了: %@  →  %@",
            "sandbox.cancelledEsc": "キャンセルしました (Esc)",
            "sandbox.cancelledOutside": "パネル外ドロップのためキャンセルしました"
        ],
        .zhHans: [
            "menu.enable": "启用 CascadeDrop",
            "menu.accessibility.granted": "辅助功能权限：已允许",
            "menu.accessibility.denied": "辅助功能权限：未允许（打开设置）",
            "menu.fullDiskAccess.granted": "完全磁盘访问权限：已允许",
            "menu.fullDiskAccess.denied": "完全磁盘访问权限：未允许（打开设置）",
            "menu.tutorial": "使用指南…",
            "menu.sandbox": "打开沙盒 (DEBUG)",
            "menu.quit": "退出 CascadeDrop",

            "panel.emptyFolder": "空文件夹",
            "slot.now": "刚刚",

            "onboarding.accessibility": "将此图标拖到上方列表中",
            "onboarding.accessibility.step": "1/2  将此图标拖到上方列表中",
            "onboarding.fullDiskAccess": "将此图标拖到完全磁盘访问权限列表",
            "onboarding.fullDiskAccess.step": "2/2  将此图标拖到完全磁盘访问权限",
            "onboarding.accessibilityGrantedNext": "已允许辅助功能！下一步：完全磁盘访问权限",
            "onboarding.allGranted": "所有权限已启用！",
            "onboarding.quitAndReopen": "打开开关后，请点击“退出并重新打开”",
            "onboarding.quitAndReopenGranted": "请点击“退出并重新打开”完成设置",
            "onboarding.relaunch": "重新启动",

            "welcome.title": "准备就绪！",
            "welcome.subtitle": "CascadeDrop 已常驻菜单栏，3 步即可开始使用。",
            "welcome.step1.title": "1. 将文件悬停在文件夹上",
            "welcome.step1.desc": "从桌面或访达拖动文件并在文件夹上短暂悬停，即可原地展开半透明级联菜单。",
            "welcome.step2.title": "2. 逐层浏览子文件夹并放下",
            "welcome.step2.desc": "将光标滑过子文件夹行即可连续展开深层目录，松开到顶部的蓝色拖放槽即可移动文件。",
            "welcome.step3.title": "3. 防覆盖与随时取消",
            "welcome.step3.desc": "同名文件自动编号重命名，不会覆盖。按 Esc 或在面板外松开即可随时取消。",
            "welcome.startButton": "开始使用"
        ],
        .zhHant: [
            "menu.enable": "啟用 CascadeDrop",
            "menu.accessibility.granted": "輔助使用權限：已允許",
            "menu.accessibility.denied": "輔助使用權限：未允許（開啟設定）",
            "menu.fullDiskAccess.granted": "完整磁碟取用權限：已允許",
            "menu.fullDiskAccess.denied": "完整磁碟取用權限：未允許（開啟設定）",
            "menu.tutorial": "使用教學…",
            "menu.sandbox": "開啟沙盒 (DEBUG)",
            "menu.quit": "結束 CascadeDrop",

            "panel.emptyFolder": "空資料夾",
            "slot.now": "剛剛",

            "onboarding.accessibility": "將此圖示拖曳到上方列表中",
            "onboarding.accessibility.step": "1/2  將此圖示拖曳到上方列表中",
            "onboarding.fullDiskAccess": "將此圖示拖曳到完整磁碟取用權限",
            "onboarding.fullDiskAccess.step": "2/2  將此圖示拖曳到完整磁碟取用權限",
            "onboarding.accessibilityGrantedNext": "已允許輔助使用！下一步：完整磁碟取用權限",
            "onboarding.allGranted": "所有權限已啟用！",
            "onboarding.quitAndReopen": "開啟後請點擊「結束並重新開啟」",
            "onboarding.quitAndReopenGranted": "請點擊「結束並重新開啟」完成設定",
            "onboarding.relaunch": "重新啟動",

            "welcome.title": "準備就緒！",
            "welcome.subtitle": "CascadeDrop 已常駐選單列，3 步驟即可開始使用。",
            "welcome.step1.title": "1. 將檔案懸停在資料夾上",
            "welcome.step1.desc": "從桌面或 Finder 拖曳檔案並在資料夾上短暫停留，即可展開半透明階層選單。",
            "welcome.step2.title": "2. 沿子資料夾展開並放下",
            "welcome.step2.desc": "移至子資料夾列即可連續展開深層目錄，放開至頂部藍色拖放槽即可移動檔案。",
            "welcome.step3.title": "3. 避免覆寫與隨時取消",
            "welcome.step3.desc": "同名檔案自動編號重新命名，按 Esc 或於面板外放開即可隨時取消。",
            "welcome.startButton": "開始使用"
        ],
        .ko: [
            "menu.enable": "CascadeDrop 활성화",
            "menu.accessibility.granted": "손쉬운 사용 권한: 허용됨",
            "menu.accessibility.denied": "손쉬운 사용 권한: 허용 안 됨 (설정 열기)",
            "menu.fullDiskAccess.granted": "전체 디스크 접근 권한: 허용됨",
            "menu.fullDiskAccess.denied": "전체 디스크 접근 권한: 허용 안 됨 (설정 열기)",
            "menu.tutorial": "사용 방법…",
            "menu.sandbox": "샌드박스 열기 (DEBUG)",
            "menu.quit": "CascadeDrop 종료",

            "panel.emptyFolder": "빈 폴더",
            "slot.now": "방금",

            "onboarding.accessibility": "이 아이콘을 위 목록으로 드래그하세요",
            "onboarding.accessibility.step": "1/2  이 아이콘을 위 목록으로 드래그하세요",
            "onboarding.fullDiskAccess": "전체 디스크 접근 목록으로 드래그하세요",
            "onboarding.fullDiskAccess.step": "2/2  전체 디스크 접근 목록으로 드래그하세요",
            "onboarding.accessibilityGrantedNext": "손쉬운 사용 허용됨! 다음: 전체 디스크 접근",
            "onboarding.allGranted": "모든 권한이 허용되었습니다!",
            "onboarding.quitAndReopen": "켠 후 ‘종료 및 다시 열기’를 누르세요",
            "onboarding.quitAndReopenGranted": "‘종료 및 다시 열기’를 눌러 완료하세요",
            "onboarding.relaunch": "재시작",

            "welcome.title": "사용할 준비가 완료되었습니다!",
            "welcome.subtitle": "CascadeDrop이 메뉴 막대에서 대기 중입니다. 3단계로 바로 사용해 보세요.",
            "welcome.step1.title": "1. 폴더 위에 파일 올리기",
            "welcome.step1.desc": "데스크탑이나 Finder에서 파일을 드래그해 폴더 위에 잠시 멈추면 반투명 계층 메뉴가 열립니다.",
            "welcome.step2.title": "2. 하위 폴더를 따라 이동 후 드롭",
            "welcome.step2.desc": "하위 폴더 행에 커서를 올리면 깊은 폴더까지 연속으로 펼쳐지며, 상단 파란 슬롯에 놓으면 이동됩니다.",
            "welcome.step3.title": "3. 덮어쓰기 방지 및 언제든 취소",
            "welcome.step3.desc": "같은 이름의 파일은 자동으로 번호가 붙어 안전하게 이동됩니다. Esc 키나 패널 바깥 드롭으로 취소할 수 있습니다.",
            "welcome.startButton": "시작하기"
        ],
        .de: [
            "menu.enable": "CascadeDrop aktivieren",
            "menu.accessibility.granted": "Bedienungshilfen: Erlaubt",
            "menu.accessibility.denied": "Bedienungshilfen: Nicht erlaubt (Einstellungen öffnen)",
            "menu.fullDiskAccess.granted": "Festplattenvollzugriff: Erlaubt",
            "menu.fullDiskAccess.denied": "Festplattenvollzugriff: Nicht erlaubt (Einstellungen öffnen)",
            "menu.tutorial": "Anleitung…",
            "menu.sandbox": "Sandbox öffnen (DEBUG)",
            "menu.quit": "CascadeDrop beenden",

            "panel.emptyFolder": "Leerer Ordner",
            "slot.now": "Jetzt",

            "onboarding.accessibility": "Symbol in die Liste oben ziehen",
            "onboarding.accessibility.step": "1/2  Symbol in die Liste oben ziehen",
            "onboarding.fullDiskAccess": "Symbol in Festplattenvollzugriff ziehen",
            "onboarding.fullDiskAccess.step": "2/2  Symbol in Festplattenvollzugriff ziehen",
            "onboarding.accessibilityGrantedNext": "Erlaubt! Weiter zu Festplattenvollzugriff",
            "onboarding.allGranted": "Alle Berechtigungen erteilt!",
            "onboarding.quitAndReopen": "Aktivieren und „Beenden & erneut öffnen“ klicken",
            "onboarding.quitAndReopenGranted": "Zum Abschließen „Beenden & erneut öffnen“ klicken",
            "onboarding.relaunch": "Neustart",

            "welcome.title": "Alles bereit!",
            "welcome.subtitle": "CascadeDrop läuft in der Menüleiste. Starte in 3 einfachen Schritten.",
            "welcome.step1.title": "1. Datei über einen Ordner ziehen",
            "welcome.step1.desc": "Ziehe eine Datei vom Schreibtisch oder Finder und halte kurz über einem Ordner an.",
            "welcome.step2.title": "2. Durch Unterordner navigieren & ablegen",
            "welcome.step2.desc": "Fahre über Unterordner, um tiefere Ebenen zu öffnen, und lasse im blauen Feld oben los.",
            "welcome.step3.title": "3. Sicher verschieben & jederzeit abbrechen",
            "welcome.step3.desc": "Doppelte Dateinamen werden automatisch nummeriert. Mit Esc oder Ablegen außerhalb abbrechen.",
            "welcome.startButton": "Loslegen"
        ],
        .fr: [
            "menu.enable": "Activer CascadeDrop",
            "menu.accessibility.granted": "Accessibilité : Autorisé",
            "menu.accessibility.denied": "Accessibilité : Non autorisé (Ouvrir Réglages)",
            "menu.fullDiskAccess.granted": "Accès complet au disque : Autorisé",
            "menu.fullDiskAccess.denied": "Accès complet au disque : Non autorisé (Ouvrir Réglages)",
            "menu.tutorial": "Mode d'emploi…",
            "menu.sandbox": "Ouvrir le bac à sable (DEBUG)",
            "menu.quit": "Quitter CascadeDrop",

            "panel.emptyFolder": "Dossier vide",
            "slot.now": "À l'instant",

            "onboarding.accessibility": "Glissez cette icône dans la liste ci-dessus",
            "onboarding.accessibility.step": "1/2  Glissez cette icône dans la liste ci-dessus",
            "onboarding.fullDiskAccess": "Glissez dans Accès complet au disque",
            "onboarding.fullDiskAccess.step": "2/2  Glissez dans Accès complet au disque",
            "onboarding.accessibilityGrantedNext": "Autorisé ! Suite : Accès complet au disque",
            "onboarding.allGranted": "Toutes les autorisations sont actives !",
            "onboarding.quitAndReopen": "Activez puis cliquez sur « Quitter et rouvrir »",
            "onboarding.quitAndReopenGranted": "Cliquez sur « Quitter et rouvrir » pour terminer",
            "onboarding.relaunch": "Relancer",

            "welcome.title": "Tout est prêt !",
            "welcome.subtitle": "CascadeDrop réside dans la barre des menus. Commencez en 3 étapes.",
            "welcome.step1.title": "1. Survolez un dossier avec un fichier",
            "welcome.step1.desc": "Glissez un fichier depuis le Bureau ou le Finder et maintenez-le sur un dossier.",
            "welcome.step2.title": "2. Naviguez dans les sous-dossiers et déposez",
            "welcome.step2.desc": "Survolez les sous-dossiers pour déployer l'arborescence, puis relâchez dans la zone bleue en haut.",
            "welcome.step3.title": "3. Déplacement sûr et annulation instantanée",
            "welcome.step3.desc": "Les doublons sont renommés automatiquement. Appuyez sur Échap ou déposez dehors pour annuler.",
            "welcome.startButton": "Commencer"
        ],
        .es: [
            "menu.enable": "Activar CascadeDrop",
            "menu.accessibility.granted": "Accesibilidad: Permitido",
            "menu.accessibility.denied": "Accesibilidad: No permitido (Abrir Ajustes)",
            "menu.fullDiskAccess.granted": "Acceso total al disco: Permitido",
            "menu.fullDiskAccess.denied": "Acceso total al disco: No permitido (Abrir Ajustes)",
            "menu.tutorial": "Cómo usar…",
            "menu.sandbox": "Abrir Sandbox (DEBUG)",
            "menu.quit": "Salir de CascadeDrop",

            "panel.emptyFolder": "Carpeta vacía",
            "slot.now": "Ahora",

            "onboarding.accessibility": "Arrastra este icono a la lista de arriba",
            "onboarding.accessibility.step": "1/2  Arrastra este icono a la lista de arriba",
            "onboarding.fullDiskAccess": "Arrastra a Acceso total al disco",
            "onboarding.fullDiskAccess.step": "2/2  Arrastra a Acceso total al disco",
            "onboarding.accessibilityGrantedNext": "¡Permitido! Siguiente: Acceso total al disco",
            "onboarding.allGranted": "¡Todos los permisos concedidos!",
            "onboarding.quitAndReopen": "Actívalo y pulsa «Salir y volver a abrir»",
            "onboarding.quitAndReopenGranted": "Pulsa «Salir y volver a abrir» para finalizar",
            "onboarding.relaunch": "Reiniciar",

            "welcome.title": "¡Todo listo!",
            "welcome.subtitle": "CascadeDrop vive en tu barra de menús. Empieza en 3 simples pasos.",
            "welcome.step1.title": "1. Pasa un archivo sobre una carpeta",
            "welcome.step1.desc": "Arrastra un archivo del Escritorio o Finder y detente brevemente sobre una carpeta.",
            "welcome.step2.title": "2. Recorre subcarpetas y suelta",
            "welcome.step2.desc": "Pasa por las subcarpetas para desplegar niveles y suelta en el espacio azul superior.",
            "welcome.step3.title": "3. Seguro y cancelable al instante",
            "welcome.step3.desc": "Los archivos repetidos se numeran sin sobrescribir. Pulsa Esc o suelta fuera para cancelar.",
            "welcome.startButton": "Empezar"
        ]
    ]
}
