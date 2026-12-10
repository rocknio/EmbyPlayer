import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openp2p_android/openp2p_android.dart';

import '../../core/dev_config.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/settings_service.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../brand_mark.dart';
import '../settings/network_form.dart';
import '../widgets.dart';

/// 首次启动的配置向导：欢迎 → 连接家里服务器 → 保存并连接，然后交给主界面。
///
/// 要填的只有一步：怎么连回家里。端口、局域网地址、节点名这些可选参数收在
/// 「高级设置」里，默认不展开——它们都有默认值，第一次用不必面对。
///
/// 填到一半会随手存草稿：切去复制 token 时被系统回收，回来接着填。
/// 点「保存并连接」才一次性落盘；保存后根页面换成连接页，链路断开重连时
/// 重连弹窗会接着展示连接进度，连通后自动进入观看模式。
/// Emby 的登录在网页端里做、由网页自己记住，App 不要求登录。
class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends ConsumerState<SetupPage> {
  /// 底部主按钮统一高度，两页之间切换时操作区不跳。
  static const _ctaStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size.fromHeight(50)),
  );

  /// 草稿存盘前缓一缓：连续打字时不必每敲一下写一次。
  static const _draftDelay = Duration(milliseconds: 400);

  bool _onWelcome = true;

  /// 存草稿用的句柄。dispose 里不能用 ref，先抓在手里。
  late final SettingsService _store = ref.read(settingsServiceProvider);
  Timer? _draftTimer;

  late final TextEditingController _token;
  late final TextEditingController _homeNode;
  late final TextEditingController _nodeName;
  late final TextEditingController _embyPort;
  late final TextEditingController _localPort;
  late final TextEditingController _lunaPort;
  late final TextEditingController _lunaLocalPort;
  late final TextEditingController _openListPort;
  late final TextEditingController _openListLocalPort;
  late final TextEditingController _lanBase;

  /// 走 OpenP2P（出门也能连）还是只在家里局域网用。
  bool _tunnelEnabled = true;
  bool _obscureToken = true;
  int _shareMbps = HomeNetworkSettings.defaultShareBandwidthMbps;
  bool _busy = false;

  /// 用户点过「保存并连接」之后才显示字段错误。没填就先标红，是在催人。
  bool _showErrors = false;

  /// 「高级设置」展开着没有。
  bool _advancedOpen = false;
  final ExpansionTileController _advanced = ExpansionTileController();

  static const _fieldIds = [
    'token',
    'homeNode',
    'embyPort',
    'localPort',
    'lanBase',
    'lunaPort',
    'lunaLocalPort',
    'openListPort',
    'openListLocalPort',
    'nodeName',
  ];

  /// 收在「高级设置」里的字段（按填写顺序）。填错时要先展开才看得见。
  static const _advancedIds = [
    'embyPort',
    'localPort',
    'lanBase',
    'lunaPort',
    'lunaLocalPort',
    'openListPort',
    'openListLocalPort',
    'nodeName',
  ];

  /// 每个字段的位置和焦点：报错时滚到第一个出错的字段、把焦点放上去。
  late final Map<String, GlobalKey> _keys = {
    for (final id in _fieldIds) id: GlobalKey(),
  };
  late final Map<String, FocusNode> _focus = {
    for (final id in _fieldIds) id: FocusNode(),
  };
  String? _error;

  @override
  void initState() {
    super.initState();
    // 上次没填完的草稿优先；没有就沿用已有设置作初值（全新安装时都是默认值）
    final network = ref.read(appSettingsProvider).network;
    final draft = _store.loadSetupDraft();
    _tunnelEnabled = draft?.tunnelEnabled ?? true;
    _token = TextEditingController(
      text:
          draft?.token ??
          // 调试构建用 --dart-define 带了 token 的话预先填上，省得在手机上敲
          (network.openP2pToken.isNotEmpty
              ? network.openP2pToken
              : DevConfig.hasOpenP2pToken
              ? DevConfig.openP2pToken
              : ''),
    );
    _homeNode = TextEditingController(
      text: draft?.homeNode ?? network.homeNode,
    );
    _nodeName = TextEditingController(
      text: draft?.nodeName ?? network.nodeName,
    );
    _embyPort = TextEditingController(
      text: draft?.embyPort ?? '${network.embyPort}',
    );
    _localPort = TextEditingController(
      text: draft?.localPort ?? '${network.localPort}',
    );
    _lunaPort = TextEditingController(
      text: draft?.lunaPort ?? '${network.lunaPort}',
    );
    _lunaLocalPort = TextEditingController(
      text: draft?.lunaLocalPort ?? '${network.lunaLocalPort}',
    );
    _openListPort = TextEditingController(
      text: draft?.openListPort ?? '${network.openListPort}',
    );
    _openListLocalPort = TextEditingController(
      text: draft?.openListLocalPort ?? '${network.openListLocalPort}',
    );
    _lanBase = TextEditingController(
      text: draft?.lanBase ?? network.manualLanBase?.toString() ?? '',
    );
    _shareMbps = draft?.shareBandwidthMbps ?? network.shareBandwidthMbps;
    if (_nodeName.text.trim().isEmpty) _suggestNodeName();
  }

  /// 本机节点名第一次用时按设备型号生成一个，用户可以改。
  Future<void> _suggestNodeName() async {
    String name;
    try {
      name = await ref.read(openP2PNodeProvider).suggestNodeName();
    } catch (_) {
      return;
    }
    if (!mounted || _nodeName.text.trim().isNotEmpty) return;
    if (!OpenP2PNodeConfig.isValidNodeName(name)) return;
    setState(() => _nodeName.text = name);
  }

  @override
  void dispose() {
    // 还有没来得及写的草稿：现在写
    if (_draftTimer != null) {
      _draftTimer!.cancel();
      unawaited(_saveDraft());
    }
    for (final controller in [
      _token,
      _homeNode,
      _nodeName,
      _embyPort,
      _localPort,
      _lunaPort,
      _lunaLocalPort,
      _openListPort,
      _openListLocalPort,
      _lanBase,
    ]) {
      controller.dispose();
    }
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// 有改动：刷新界面，并把草稿排上。
  void _edited() {
    setState(() {});
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDelay, _saveDraft);
  }

  Future<void> _saveDraft() async {
    _draftTimer = null;
    await _store.saveSetupDraft(_draft());
  }

  SetupDraft _draft() => SetupDraft(
    tunnelEnabled: _tunnelEnabled,
    token: _token.text,
    homeNode: _homeNode.text,
    nodeName: _nodeName.text,
    embyPort: _embyPort.text,
    localPort: _localPort.text,
    lunaPort: _lunaPort.text,
    lunaLocalPort: _lunaLocalPort.text,
    openListPort: _openListPort.text,
    openListLocalPort: _openListLocalPort.text,
    lanBase: _lanBase.text,
    shareBandwidthMbps: _shareMbps,
  );

  // token 是从网页或聊天软件里复制来的，可能带着看不见的空白字符
  String? get _tokenError {
    final token = OpenP2PNodeConfig.normalizeToken(_token.text);
    if (token.isEmpty) return '请填写 OpenP2P token';
    if (!OpenP2PNodeConfig.isValidToken(token)) {
      return 'OpenP2P token 是一串数字，在 openp2p.cn 的节点页复制';
    }
    return null;
  }

  String? get _homeNodeError =>
      _homeNode.text.trim().isEmpty ? '填家里服务器在 OpenP2P 里的节点名' : null;

  /// 本机节点名留空合法（保存时自动生成），填了就要合法。
  String? get _nodeNameError {
    final name = _nodeName.text.trim();
    if (name.isEmpty) return null;
    if (!OpenP2PNodeConfig.isValidNodeName(name)) return '节点名要 8–31 个字符';
    return null;
  }

  String? _portError(String? value) {
    final port = int.tryParse(value ?? '');
    if (port == null || port < 1 || port > 65535) return '1–65535 之间的端口号';
    return null;
  }

  String? get _lanBaseError {
    final text = _lanBase.text.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '要像 http://192.168.1.10:8096 这样';
    }
    return null;
  }

  String? _errorOf(String id) => switch (id) {
    'token' => _tokenError,
    'homeNode' => _homeNodeError,
    'embyPort' => _portError(_embyPort.text),
    'localPort' => _portError(_localPort.text),
    'lanBase' => _lanBaseError,
    'lunaPort' => _portError(_lunaPort.text),
    'lunaLocalPort' => _portError(_lunaLocalPort.text),
    'openListPort' => _portError(_openListPort.text),
    'openListLocalPort' => _portError(_openListLocalPort.text),
    'nodeName' => _nodeNameError,
    _ => null,
  };

  /// 第一个出错的字段（按填写顺序）；null 表示可以保存。
  String? get _firstInvalid {
    for (final id in [
      if (_tunnelEnabled) ...['token', 'homeNode'],
      ..._advancedIds,
    ]) {
      if (_errorOf(id) != null) return id;
    }
    return null;
  }

  /// 点了保存但还差东西：把差什么标出来，停在原处。
  ///
  /// 出错的字段可能在屏幕外（大字号、小屏），或者收在「高级设置」里没展开：
  /// 把它展开、滚进来、把焦点放上去，不然点完按钮什么都没发生。
  bool _gate() {
    final invalid = _firstInvalid;
    if (invalid == null) return true;
    setState(() => _showErrors = true);
    var wait = Duration.zero;
    if (_advancedIds.contains(invalid) && !_advancedOpen) {
      _advanced.expand();
      // 等展开动画走完再滚：展开过程中字段还在往下挪
      wait =
          AppMotion.of(context, AppMotion.swap) +
          const Duration(milliseconds: 50);
    }
    Future<void>.delayed(wait, () {
      if (mounted) _reveal(invalid);
    });
    return false;
  }

  /// 把出错的字段滚进视野、放上焦点。
  void _reveal(String id) {
    final target = _keys[id]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.1,
      duration: AppMotion.of(context, AppMotion.swap),
    );
    _focus[id]?.requestFocus();
  }

  void _go(bool welcome) {
    if (_busy) return;
    // 收起键盘：下一页的输入框不自动聚焦，避免小屏上一进来就被键盘盖住
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _onWelcome = welcome);
  }

  /// 完成：一次性落盘并标记配置完成，之后根页面换成连接页、进度交给重连弹窗。
  Future<void> _finish() async {
    var network = _buildNetwork();
    // 本机节点名留空（自动生成的建议没拿到）时按设备型号补一个
    if (network.nodeName.isEmpty && network.hasToken) {
      try {
        network = network.copyWith(
          nodeName: (await ref.read(openP2PNodeProvider).suggestNodeName())
              .trim(),
        );
      } catch (_) {}
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await saveNetwork(ref, network);
      await ref.read(appSettingsProvider.notifier).markSetupDone();
      // 配置已落盘，草稿用不上了
      _draftTimer?.cancel();
      _draftTimer = null;
      await _store.clearSetupDraft();
      // 根页面此刻已换成连接页，不需要再导航
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '配置没能保存（$e），请重试';
      });
    }
  }

  HomeNetworkSettings _buildNetwork() {
    final lanBase = _lanBase.text.trim();
    final token = _tunnelEnabled
        ? OpenP2PNodeConfig.normalizeToken(_token.text)
        : '';
    return HomeNetworkSettings(
      homeNode: _homeNode.text.trim(),
      openP2pToken: token,
      nodeName: _nodeName.text.trim(),
      embyPort: int.parse(_embyPort.text),
      localPort: int.parse(_localPort.text),
      lunaPort: int.parse(_lunaPort.text),
      lunaLocalPort: int.parse(_lunaLocalPort.text),
      openListPort: int.parse(_openListPort.text),
      openListLocalPort: int.parse(_openListLocalPort.text),
      shareBandwidthMbps: _shareMbps,
      manualLanBase: lanBase.isEmpty ? null : Uri.parse(lanBase),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 欢迎页再往回没有内容了，交给系统（根路由的默认行为）
      canPop: _onWelcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(true);
      },
      child: Scaffold(
        backgroundColor: context.palette.bg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: AppMotion.of(context, AppMotion.swap),
                  transitionBuilder: _pageTransition,
                  // 切换器默认把子项摆在正中：内容不足一屏时整块浮在中间，
                  // 键盘一弹出还会上下跳。让它占满、顶对齐
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.topCenter,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_onWelcome),
                    child: _onWelcome ? _welcome() : _connectStep(),
                  ),
                ),
              ),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  /// 换页：新页自下方轻移淡入，仅 Transform / Opacity。
  Widget _pageTransition(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }

  Widget _welcome() {
    final theme = Theme.of(context);
    final palette = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: ConstrainedBox(
          // 不满一屏时在版面里居中；矮屏、大字号放不下就滚动
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.sheet),
                    ),
                    // 和启动器图标同一个记号：拱门 + 播放
                    child: BrandMark(size: 48, color: palette.accent),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'EmbyPlayer',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '一键打通 OpenP2P 隧道，看家里 Emby 和 LunaTV',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 36),
              Text(
                '只需一步，把家里服务器接进来',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              // 先说要准备什么：token 要去别的应用里复制，到了填写那一步才发现就晚了
              InsetSectionCard(
                child: Column(
                  children: [
                    const _PrepareRow(
                      number: 1,
                      title: 'OpenP2P token',
                      description: '账号级 node token，在 openp2p.cn 的「节点」页复制',
                    ),
                    const Divider(indent: 50),
                    const _PrepareRow(
                      number: 2,
                      title: '家里服务器的节点名',
                      description: '家里那台机器在 OpenP2P 里的名字',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '只在家里 Wi-Fi 用的话，两样都不用准备。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 唯一要填的一步。
  Widget _connectStep() {
    final theme = Theme.of(context);
    final palette = context.palette;
    // 只有几张卡片，一次全建出来：惰性列表不会构建屏幕外的字段，
    // 报错时就没法把它们滚进屏幕
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Heading(
            icon: Icons.hub_outlined,
            title: '连接家里服务器',
            subtitle: '选一种方式连回家里。能配 OpenP2P 就选它，出门也能看。',
          ),
          const SizedBox(height: 18),
          InsetSectionCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ChoiceTile(
                  icon: Icons.public,
                  title: 'OpenP2P 内网穿透',
                  subtitle: 'App 内置节点，出门在外也能连回家里',
                  selected: _tunnelEnabled,
                  onTap: () {
                    _tunnelEnabled = true;
                    _edited();
                  },
                ),
                const Divider(indent: 16),
                ChoiceTile(
                  icon: Icons.home_outlined,
                  title: '仅家里 Wi-Fi',
                  subtitle: '只在家里局域网使用，不配 OpenP2P',
                  selected: !_tunnelEnabled,
                  onTap: () {
                    _tunnelEnabled = false;
                    _edited();
                  },
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: AppMotion.of(context, AppMotion.swap),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _tunnelEnabled ? _tunnelFields() : _lanOnlyNote(),
            ),
          ),
          const SizedBox(height: 14),
          _advancedSettings(),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.bad),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tunnelFields() {
    return InsetSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 选了 OpenP2P 就把它说清楚：这是什么、为什么要它，以及它的代价
          const _Explainer(
            text:
                'OpenP2P 是一个互助的内网穿透网络：手机和家里服务器各跑一个节点，'
                '中间建一条加密隧道，出门在外也能连回家里。'
                '因为是互助的，你的节点也会替别人中转流量。',
          ),
          const SizedBox(height: fieldGap),
          TextField(
            key: _keys['token'],
            focusNode: _focus['token'],
            controller: _token,
            obscureText: _obscureToken,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')),
            ],
            onChanged: (_) => _edited(),
            decoration: InputDecoration(
              labelText: 'OpenP2P token',
              helperText: '账号级 node token，在 openp2p.cn 的「节点」页复制',
              helperMaxLines: 2,
              errorMaxLines: 2,
              errorText: _showErrors ? _tokenError : null,
              suffixIcon: IconButton(
                tooltip: _obscureToken ? '显示 token' : '隐藏 token',
                onPressed: () => setState(() => _obscureToken = !_obscureToken),
                icon: Icon(
                  _obscureToken
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: fieldGap),
          TextField(
            key: _keys['homeNode'],
            focusNode: _focus['homeNode'],
            controller: _homeNode,
            autocorrect: false,
            textCapitalization: TextCapitalization.none,
            onChanged: (_) => _edited(),
            decoration: InputDecoration(
              labelText: '家里服务器的节点名',
              errorText: _showErrors ? _homeNodeError : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _lanOnlyNote() {
    final theme = Theme.of(context);
    return Text(
      '在家里 Wi-Fi 下会自动找到 Emby；路由器换了地址时，可在高级设置里手动填局域网地址。',
      style: theme.textTheme.bodySmall?.copyWith(color: context.palette.muted),
    );
  }

  /// 可选参数：都有默认值，默认收着。展开后按「Emby / LunaTV / 隧道」分组。
  Widget _advancedSettings() {
    final theme = Theme.of(context);
    return InsetSectionCard(
      padding: EdgeInsets.zero,
      // 水波纹和展开的内容都裁在卡片的圆角里
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: ExpansionTile(
          controller: _advanced,
          expansionAnimationStyle: AnimationStyle(
            duration: AppMotion.of(context, AppMotion.swap),
          ),
          onExpansionChanged: (open) => setState(() => _advancedOpen = open),
          // 卡片自己有描边，不再要 Material 默认的上下两条线
          shape: const Border(),
          title: Text(
            '高级设置',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '端口、局域网地址、节点名都有默认值，一般不用改',
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.palette.muted,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionLabel('Emby', first: true),
                _numberField(
                  id: 'embyPort',
                  controller: _embyPort,
                  label: '家里 Emby 的端口',
                  helper:
                      'Emby 网页端用的端口，默认 ${HomeNetworkSettings.defaultEmbyPort}',
                  error: _portError(_embyPort.text),
                ),
                const SizedBox(height: fieldGap),
                _numberField(
                  id: 'localPort',
                  controller: _localPort,
                  label: 'Emby 本机转发端口',
                  helper: '隧道在本机监听的端口，一般不用改',
                  error: _portError(_localPort.text),
                ),
                const SizedBox(height: fieldGap),
                TextField(
                  key: _keys['lanBase'],
                  focusNode: _focus['lanBase'],
                  controller: _lanBase,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  keyboardType: TextInputType.url,
                  onChanged: (_) => _edited(),
                  decoration: InputDecoration(
                    labelText: '家里 Emby 的局域网地址',
                    helperText: '可不填：自动发现；路由器换了地址时填上更快',
                    errorText: _showErrors ? _lanBaseError : null,
                    errorMaxLines: 2,
                  ),
                ),
                const SectionLabel('LunaTV'),
                _numberField(
                  id: 'lunaPort',
                  controller: _lunaPort,
                  label: '家里 LunaTV 的端口',
                  helper:
                      '与 Emby 同机的 LunaTV，默认 ${HomeNetworkSettings.defaultLunaPort}',
                  error: _portError(_lunaPort.text),
                ),
                const SizedBox(height: fieldGap),
                _numberField(
                  id: 'lunaLocalPort',
                  controller: _lunaLocalPort,
                  label: 'LunaTV 本机转发端口',
                  helper: '隧道在本机监听的端口，一般不用改',
                  error: _portError(_lunaLocalPort.text),
                ),
                const SectionLabel('OpenList'),
                _numberField(
                  id: 'openListPort',
                  controller: _openListPort,
                  label: '家里 OpenList 的端口',
                  helper: '和 OpenListPlayer 共用隧道时用得上，默认 5244',
                  error: _portError(_openListPort.text),
                ),
                const SizedBox(height: fieldGap),
                _numberField(
                  id: 'openListLocalPort',
                  controller: _openListLocalPort,
                  label: 'OpenList 本机转发端口',
                  helper: '和 OpenListPlayer 的默认值一致，先用先建',
                  error: _portError(_openListLocalPort.text),
                ),
                // 共享带宽和本机节点名是 OpenP2P 的事，只在家里局域网用的话用不上
                if (_tunnelEnabled) ...[
                  const SectionLabel('隧道'),
                  DropdownButtonFormField<int>(
                    // 选中项占满剩余宽度：大字号下文字和箭头挤在一行会溢出
                    isExpanded: true,
                    initialValue: _shareMbps,
                    decoration: const InputDecoration(
                      labelText: '给别人的节点共享带宽',
                      helperText: 'OpenP2P 是互助网络：自己的节点也会替别人中转',
                      helperMaxLines: 2,
                    ),
                    items: [
                      for (final mbps in const [2, 5, 10, 20, 50])
                        DropdownMenuItem(
                          value: mbps,
                          child: Text('$mbps Mbps'),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            _shareMbps = value ?? _shareMbps;
                            _edited();
                          },
                  ),
                  const SizedBox(height: fieldGap),
                  TextField(
                    key: _keys['nodeName'],
                    focusNode: _focus['nodeName'],
                    controller: _nodeName,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.none,
                    onChanged: (_) => _edited(),
                    decoration: InputDecoration(
                      labelText: '这台设备的节点名（留空自动生成）',
                      helperText: '设备型号加 4 位随机，可以改',
                      errorText: _showErrors ? _nodeNameError : null,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 高级设置里只收数字的字段（端口）。
  Widget _numberField({
    required String id,
    required TextEditingController controller,
    required String label,
    required String helper,
    required String? error,
  }) {
    return TextField(
      key: _keys[id],
      focusNode: _focus[id],
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => _edited(),
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        errorText: _showErrors ? error : null,
      ),
    );
  }

  Widget _footer() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _onWelcome ? 24 : 20,
        8,
        _onWelcome ? 24 : 20,
        12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            style: _ctaStyle,
            onPressed: _busy
                ? null
                : _onWelcome
                ? () => _go(false)
                : _save,
            child: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _ctaLabel(_onWelcome ? '开始配置' : '保存并连接', arrow: _onWelcome),
          ),
        ],
      ),
    );
  }

  /// 主按钮里的文字：通向下一步的带箭头，终点不带。
  ///
  /// 颜色要自己指定成主色底上的前景色：主题字色带着正文的颜色，
  /// 写上去会盖掉按钮自己的前景色（浅色下就成了黑字压陶土橙）。
  Widget _ctaLabel(String text, {required bool arrow}) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: theme.textTheme.titleMedium?.copyWith(
            color: context.palette.onAccent,
          ),
        ),
        if (arrow) ...[
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ],
    );
  }

  /// 按钮不置灰：灰按钮说不清差什么，点了才告诉他。
  void _save() {
    if (_busy) return;
    if (!_gate()) return;
    _finish();
  }
}

/// 页面抬头：图标 + 标题 + 说明。
class _Heading extends StatelessWidget {
  const _Heading({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: palette.accentSoft,
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          child: Icon(icon, size: 22, color: palette.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 欢迎页的「要准备的东西」行：序号角标 + 名字 + 一句话说明。
class _PrepareRow extends StatelessWidget {
  const _PrepareRow({
    required this.number,
    required this.title,
    required this.description,
  });

  final int number;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.raised,
              borderRadius: BorderRadius.circular(AppRadius.small),
            ),
            child: Text(
              '$number',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: palette.accent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一句说明：前面带个信息图标，不用色条。
class _Explainer extends StatelessWidget {
  const _Explainer({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.info_outline, size: 16, color: palette.muted),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.muted,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
