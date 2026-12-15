# Role & Goal
あなたはmacOSのシステムプログラミングおよび超軽量ネイティブアプリ設計（Swift / AppKit / Core Animation / CoreGraphics / Accessibility API）のエキスパートです。
デスクトップやFinder上でファイルをフォルダへドラッグ＆ドロップする際、新規Finderウィンドウを開かずに**半透明のフローティング・カスケードパネル（階層メニュー群）をその場で展開し、深いサブフォルダへ直接ファイルを移動できる超軽量macOSメニューバー常駐アプリ**を設計・実装してください。

---

# 1. 最優先制約：超軽量・低リソース設計（Performance Budget）
以下を設計の最優先ルールとして厳守してください。

- **依存関係ゼロ**: 外部パッケージ（SPMライブラリ等）は一切使用しない。Apple標準フレームワーク（`AppKit`, `CoreGraphics`, `ApplicationServices`, `UniformTypeIdentifiers`）のみで構成する。
- **Pure AppKit + Core Animation（SwiftUI不使用）**:
  - パネルUI・メニューバー・アニメーションはすべて `NSPanel`, `NSVisualEffectView`, `NSView`, `CALayer`, `CASpringAnimation` で実装する（`NSHostingView` の初期化コスト・メモリオーバーヘッド・レイアウト再計算を避ける）。
- **待機時CPU 0.0%（完全イベント駆動・常時ポーリング禁止）**:
  - ドラッグ操作をしていない待機中はタイマーもAccessibility問い合わせも一切動かさない。
  - グローバルマウスイベント監視は最小限の `NSEvent.addGlobalMonitorForEvents`（またはパッシブな `CGEventTap`）で `.leftMouseDragged` のみを起点とし、**`NSPasteboard(name: .drag).changeCount` に変化があり、かつファイルURLが含まれる場合のみ**アクティブ状態へ移行する。`.leftMouseUp` またはキャンセル時に即座に全タイマー・監視状態を休止させる。
  - `AXUIElementCopyElementAtPosition`（重いIPC呼び出し）はマウス移動ごとに呼ばず、カーソル速度が落ちたタイミング（静止判定 `~100ms` のデバウンス後）にのみ実行する。
- **メモリ最適化とリソース再利用**:
  - パネル（`NSPanel`）はドラッグのたびに生成・破棄せず、最大深度分（例: 6枚程度）をプールして再利用（非表示時は `orderOut` して配列データのみ解放）する。
  - ファイルアイコンはフル解像度を毎回取得せず、`NSCache<NSString, NSImage>` で **UTType（拡張子）単位にキャッシュ**し、`16×16pt` にリサイズして保持する。
  - ディレクトリ一覧取得は `FileManager.default.contentsOfDirectory(at:includingPropertiesForKeys:options:)` で `.isDirectoryKey` と `.contentModificationDateKey` のみプリフェッチし、`.skipsHiddenFiles` と `.skipsPackageDescendants` を指定して非同期キュー（`DispatchQueue.global(qos: .userInteractive)`）で実行する。
- **アプリ構成**:
  - `LSUIElement = true`（Dockアイコンなし）
  - メニューバー常駐は `NSStatusBar.system.statusItem` + 最小限の `NSMenu`（有効/無効トグル、アクセシビリティ権限状態、デバッグ用サンドボックス起動、終了）のみ。
  - 目標フットプリント: 待機時RAM `25MB` 以下、待機時CPU `0%`、アニメーション時 `120Hz (ProMotion)` 安定動作。

---

# 2. コアユーザー体験（再現すべき動作フロー）
1. **ドラッグ検知**: ユーザーがデスクトップまたはFinder上のファイル（例: `Invoice December.pdf`）をドラッグ開始する。
2. **ルートフォルダ展開**: ドラッグしたままデスクトップ／Finder上のフォルダ（例: `Clients`）上で短時間ホバーすると、そのフォルダの隣（空きスペース側）に第1階層の半透明フローティングパネルが展開される。
3. **階層カスケード展開**: ドラッグを続けたままサブフォルダ行（例: `Juniper Studio` → `2026` → `Invoices`）へホバーすると、隣接して子パネルが次々と展開される。
   - 辿ってきた上位の親行（`Juniper Studio`, `2026`）は**半透明グレーハイライト**で経路を保持する。
   - 現在のドロップ対象となる直近フォルダ行（`Invoices`）は**macOSアクセントブルー**を維持する。
4. **ドロップ・スロット展開**: 末端のファイル一覧パネル（`Invoices` の中身）にカーソルが入ると、リスト最上部に青い枠線の空スロット（Drop Target Slot）がアニメーションで開き、既存ファイル一覧が下へ押し出される。
5. **ドロップ着地＆実移動**: マウスを離すと、カーソルに追従していたミニファイルアイコンが空スロット左端へ吸い込まれるように着地する。着地直後にスロットがアクセントブルー塗りつぶしへ切り替わり、`[アイコン] Invoice December.pdf` と右端 `Now` を表示し、バックグラウンドで実ファイルを移動する。
6. **逆順カスケード終了**: 完了表示後（またはカーソルがパネル外へ出た後）、青い完了ハイライトが通常行へ戻ると同時に、**最深階層のパネルからルートパネルへ向かって逆順・時差（スタッガー）で滑らかにフェードアウトして閉じる**。

---

# 3. UI・デザイン詳細仕様（macOS Dark Glassmorphism）

## 3.1 フローティングパネル（`CascadePanel: NSPanel`）
- **ウィンドウ属性**:
  - `styleMask = [.borderless, .nonactivatingPanel]`
  - `isOpaque = false`, `backgroundColor = .clear`
  - `level = .popUpMenu`（または `.floating`）、`hasShadow = true`
  - `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]`
  - フォーカスを奪わない（`canBecomeKey = false`, `canBecomeMain = false`）
- **マテリアル**:
  - `NSVisualEffectView`（`material = .hudWindow`, `blendingMode = .behindWindow`, `state = .active`, `appearance = NSAppearance(named: .darkAqua)`）
  - 上から薄いダークティントレイヤー（`NSColor(white: 0.12, alpha: 0.42)`）を重ねて背景壁紙に関わらず高い可読性を確保
- **角丸・枠線**:
  - `layer.cornerRadius = 12`, `layer.cornerCurve = .continuous`, `layer.masksToBounds = true`
  - 外周に極細のスペキュラ境界線（`borderWidth = 0.75`, `borderColor = NSColor(white: 1.0, alpha: 0.16).cgColor`）
- **サイズ・余白**:
  - 内側余白（padding）: 上下左右 `6pt`
  - フォルダパネル幅: `190pt`〜`220pt`（テキスト幅に応じて計算、超過時は末尾省略）
  - ファイルパネル幅: `250pt`〜`280pt`
  - 最大高さ: 対象スクリーンの `visibleFrame.height * 0.6`（超過時は軽量な `NSScrollView` で縦スクロール対応）

## 3.2 行デザイン（`CascadeRowView`）
- **高さ**: `28pt`、角丸 `6pt`（`cornerCurve = .continuous`、パネル角丸 `12pt` − 余白 `6pt` の同心円設計）
- **水平パディング**: 左右 `8pt`、要素間ギャップ `7pt`
- **アイコン**: `16×16pt`（フォルダは標準ブルーフォルダ、ファイルはUTTypeに応じたアイコン）
- **タイポグラフィ**:
  - 名称: `NSFont.systemFont(ofSize: 13, weight: .regular)`、`NSColor(white: 1.0, alpha: 0.92)`
  - 日付メタ情報（ファイル行右端）: `NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)`、`NSColor(white: 1.0, alpha: 0.48)`、形式は短縮日付（例: `2 Dec`, `3 Nov`）、ドロップ直後は `Now`
  - 右端シェブロン（フォルダ行）: SF Symbol `chevron.right`（`10pt`, `.semibold`, 通常時 `alpha: 0.45`, 選択時 `alpha: 0.95`）

## 3.3 行の5つの視覚状態
1. **Normal**: 背景透明
2. **Active / Target Folder**: `NSColor.controlAccentColor`（`#0A84FF`）塗りつぶし、テキスト・アイコンは白
3. **Ancestor Path（展開済み上位親行）**: 半透明グレー（`NSColor(white: 1.0, alpha: 0.15)`）塗りつぶし
4. **Drop Target Slot（ドロップ受け入れ前）**: 背景 `NSColor.controlAccentColor.withAlphaComponent(0.08)`、枠線 `1.5pt` の `NSColor.controlAccentColor`、中身は空
5. **Dropped Confirmation（ドロップ着地直後）**: `NSColor.controlAccentColor` 塗りつぶし、左にファイルアイコン＋ファイル名、右端に `Now`（その後、クローズ開始前に通常行背景へフェード）

---

# 4. 機能＆インタラクション詳細仕様

## 4.1 ドラッグ＆ホバー検知
- **Spring-loading遅延**:
  - デスクトップ／Finderのルートフォルダへのホバー: `240ms`
  - パネル内のサブフォルダ行へのホバー: `180ms`
- **カーソル追従ミニアイコン**:
  - カーソルがパネル領域内に入ったら、軽量なオーバーレイウィンドウ（またはドラッグイメージ代替の小型 `NSPanel`, `ignoresMouseEvents = true`）で `22×28pt` 程度のコンパクトなファイルアイコンをカーソル右下に追従表示し、パネル内リストの文字を隠さないようにする。

## 4.2 スマートポジショニング
- **展開方向の自動決定**:
  - ルートフォルダ（または親パネル）が画面右端に近い場合は**左方向へカスケード展開**し、左側に十分な余白がなければ**右方向へ展開**する。
  - パネル間の水平ギャップは `6pt`。
- **Y座標の整列**:
  - 子パネルの上端（最初の行の位置）を、展開元となった親行のY座標に水平揃えする。
  - 画面上下（メニューバー・Dock含む `NSScreen.visibleFrame`）からはみ出す場合は画面内に収まるようクランプする。

## 4.3 斜め移動の保護（Safe Triangle）
- 親パネルの行から展開中の子パネルへ向かってカーソルを斜めに移動する際、隣接する別のフォルダ行を横切っても即座にパネルが切り替わらないよう、**カーソル直前位置と子パネルの上下角を結ぶ三角形（Safe Triangle）内への移動中はホバー切替を保留する**軽量な幾何判定を実装する。

## 4.4 安全なファイル移動とソート
- **ファイル移動**:
  - `FileManager.default.moveItem(at:to:)` を非同期で実行。
  - 移動先に同名ファイルが存在する場合は上書きせず、連番リネーム（例: `Invoice December 2.pdf`）で安全に回避する。
  - 複数ファイル同時ドラッグにも対応する。
- **ソート**:
  - フォルダ行は名前自然順（`localizedStandardCompare`）で昇順、ファイル行は更新日時降順（新しい順）。フォルダとファイルが混在する場合はフォルダを先頭に配置し、最上部にドロップ・スロットを出現させる。
- **キャンセル**:
  - パネル外でドロップした場合、またはドラッグ中に `Esc` キーが押された場合は移動を行わず即座に全パネルを閉じる。

## 4.5 権限チェックと軽量デバッグモード
- 初回起動時にアクセシビリティ権限（`AXIsProcessTrustedWithOptions`）を確認し、未許可ならシステム設定のプライバシー画面へ誘導するシンプルなアラートを出す。
- `#if DEBUG` 限定で、実ファイルやAX権限なしでもモックのデスクトップ階層（`Clients > Juniper Studio > 2026 > Invoices` と `Invoice December.pdf`）上で全UIとアニメーションを単体検証できる**軽量Sandboxウィンドウ**をメニューから開けるようにする（Releaseビルドには含めずバイナリサイズを抑える）。

---

# 5. Core Animation 仕様（120Hz滑らか動作）
すべてのアニメーションはメインスレッドのレイアウト再計算を最小限に抑え、GPU合成されるプロパティ（`opacity`, `transform`, `position`）を中心にアニメーションさせること。

1. **パネル出現**:
   - 展開元側へ `±10pt` オフセット・`scale: 0.96`・`opacity: 0` の状態から、`offset: 0`・`scale: 1.0`・`opacity: 1.0` へスプリング補間（`CASpringAnimation`: `mass: 1.0, stiffness: 320, damping: 28` 相当、約 `0.24s`）。
2. **行ホバー／ハイライト切替**:
   - `CATransaction` / `NSAnimationContext` で `0.10s` `.easeOut` 補間。
3. **ドロップ・スロット開閉**:
   - ターゲットパネル内へカーソル進入時、最上部スロットが高さ `0 → 28pt` に展開し、下位の行コンテナの `transform.translation.y` をスプリング補間（約 `0.24s`）で押し下げる。カーソルが離れたら逆再生で閉じる。
4. **ドロップ吸い込み＆確定**:
   - ドロップ瞬間、追従ミニアイコンを現在座標からスロット左端アイコン座標へ `0.16s` のスプリングアニメーションで移動・縮小フィットさせる。
   - 着地タイミングでスロットの青い枠線から**アクセントブルー塗りつぶし＋ファイル名＋`Now`**へ `0.14s` でクロスフェードする。
5. **逆順スタッガー解散**:
   - 完了表示を約 `0.55s` 保持したのち（またはカーソル離脱後）、最深パネル（`depth = N-1`）からルートパネル（`depth = 0`）へ向かって **`65ms` 間隔のディレイ**で順番に閉じる。
   - 各パネルは `opacity: 1 → 0` + `scale: 1.0 → 0.97` + 展開元方向へ `6pt` スライド（`0.18s`, `.easeIn`）。

---

# 6. 出力・実装手順
まず `Package.swift` を含む最小限のプロジェクト構成と各ファイルの責務（設計図）を提示し、その後以下の順でコンパイル可能な完全なSwiftコードを出力してください。

1. **Step 1: プロジェクト構成 & 軽量モデル層**
   - `Package.swift`（Swift 5.9+, macOS 14+, 外部依存ゼロ）
   - `FileNode`, `IconCache`（UTTypeベースキャッシュ）, `SafeTriangleGeometry`, `SmartPositioner`
2. **Step 2: Pure AppKit UI & Core Animation層**
   - `CascadePanel`（プール再利用対応）, `CascadeRowView`, `DropSlotView`, `FloatingDragBadge`, `CascadeCoordinator`（出現・スロット開閉・吸い込み着地・逆順スタッガー解散アニメーション）
3. **Step 3: macOSシステム連携層（待機時CPU 0%設計）**
   - `DragMonitor`（`NSEvent` + `NSPasteboard(.drag)` のイベント駆動監視）
   - `FinderAXInspector`（静止デバウンス付き `AXUIElement` フォルダパス・矩形取得）
   - `SafeFileMover`（重複リネーム対応の非同期移動）
   - `AppDelegate`（`NSStatusItem` メニューバー常駐 + 権限チェック）
4. **Step 4: `#if DEBUG` 軽量Sandbox検証ウィンドウ**
   - モックデスクトップ上で動画と同じドラッグ＆ドロップ一連動作を即座にテストできる検証ビュー
