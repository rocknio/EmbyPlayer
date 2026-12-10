import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openp2p_android/openp2p_android.dart';

import '../../core/dev_config.dart';
import '../../core/settings/app_settings.dart';
import '../../core/system/system_permissions.dart';
import '../../providers.dart';
import '../app_theme.dart';
import '../error_text.dart';
import '../widgets.dart';

/// 保存家里的网络设置并让节点按新设置启动。
///
/// 先要通知权限再保存：节点是前台服务，通知发出来时权限没给的话那条常驻通知不会显示。
Future<void> saveNetwork(WidgetRef ref, HomeNetworkSettings network) async {
  // 先把要用的都拿出来：下面有等待，等完之后这个 ref 不一定还能用
  final settings = ref.read(appSettingsProvider.notifier);
  final nodes = ref.read(nodeManagerProvider.notifier);
  if (network.hasToken) await SystemPermissions.requestNotifications();
  await settings.updateNetwork(network);
  // 设置一变节点托管就会按新设置重启；这里再确保一次，对付之前被停掉的情况
  await nodes.ensureTunnel();
}

/// 家里网络的配置表单：按「OpenP2P / Emby / LunaTV」分三组。
///
/// token 留空表示只在家里局域网用，这时节点名、共享带宽都用不上，表单不问。
class NetworkSettingsForm extends ConsumerStatefulWidget {
  const NetworkSettingsForm({
    super.key,
    required this.onSaved,
    this.saveLabel = '保存',
  });

  /// 表单校验通过后调用，由外部负责保存；抛出的异常会显示在按钮下面。
  final Future<void> Function(HomeNetworkSettings network) onSaved;
  final String saveLabel;

  @override
  ConsumerState<NetworkSettingsForm> createState() =>
      _NetworkSettingsFormState();
}

class _NetworkSettingsFormState extends ConsumerState<NetworkSettingsForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _token;
  late final TextEditingController _nodeName;
  late final TextEditingController _homeNode;
  late final TextEditingController _embyPort;
  late final TextEditingController _localPort;
  late final TextEditingController _lunaPort;
  late final TextEditingController _lunaLocalPort;
  late final TextEditingController _openListPort;
  late final TextEditingController _openListLocalPort;
  late final TextEditingController _lanBase;
  late int _shareMbps;
  bool _obscureToken = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final network = ref.read(appSettingsProvider).network;
    _token = TextEditingController(
      // 调试构建用 --dart-define 带了 token 的话预先填上，省得在手机上敲
      text: network.openP2pToken.isNotEmpty
          ? network.openP2pToken
          : DevConfig.hasOpenP2pToken
          ? DevConfig.openP2pToken
          : '',
    );
    _nodeName = TextEditingController(text: network.nodeName);
    _homeNode = TextEditingController(text: network.homeNode);
    _embyPort = TextEditingController(text: '${network.embyPort}');
    _localPort = TextEditingController(text: '${network.localPort}');
    _lunaPort = TextEditingController(text: '${network.lunaPort}');
    _lunaLocalPort = TextEditingController(text: '${network.lunaLocalPort}');
    _openListPort = TextEditingController(text: '${network.openListPort}');
    _openListLocalPort = TextEditingController(
      text: '${network.openListLocalPort}',
    );
    _lanBase = TextEditingController(
      text: network.manualLanBase?.toString() ?? '',
    );
    _shareMbps = network.shareBandwidthMbps;
    if (network.nodeName.isEmpty) _suggestNodeName();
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
    for (final controller in [
      _token,
      _nodeName,
      _homeNode,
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
    super.dispose();
  }

  /// 填了 token 才会起节点；没填就是只在家里局域网用，节点名这些都不问。
  bool get _tunnelEnabled =>
      OpenP2PNodeConfig.normalizeToken(_token.text).isNotEmpty;

  // token 是从网页或聊天软件里复制来的，可能带着看不见的空白字符；留空表示只在家里局域网用
  String? _validateToken(String? value) {
    final token = OpenP2PNodeConfig.normalizeToken(value ?? '');
    if (token.isEmpty) return null;
    if (!OpenP2PNodeConfig.isValidToken(token)) {
      return 'OpenP2P token 是一串数字，在 openp2p.cn 的节点页复制';
    }
    return null;
  }

  String? _validateNodeName(String? value) {
    final name = value?.trim() ?? '';
    if (!OpenP2PNodeConfig.isValidNodeName(name)) return '节点名要 8–31 个字符';
    return null;
  }

  String? _validateHomeNode(String? value) {
    if (value?.trim().isEmpty ?? true) return '填家里服务器在 OpenP2P 里的节点名';
    return null;
  }

  String? _validatePort(String? value) {
    final port = int.tryParse(value ?? '');
    if (port == null || port < 1 || port > 65535) return '1–65535 之间的端口号';
    return null;
  }

  String? _validateLanBase(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '要像 http://192.168.1.10:8096 这样';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final lanBase = _lanBase.text.trim();
    final tunnel = _tunnelEnabled;
    final network = HomeNetworkSettings(
      homeNode: _homeNode.text.trim(),
      openP2pToken: tunnel ? OpenP2PNodeConfig.normalizeToken(_token.text) : '',
      nodeName: tunnel ? _nodeName.text.trim() : '',
      embyPort: int.parse(_embyPort.text),
      localPort: int.parse(_localPort.text),
      lunaPort: int.parse(_lunaPort.text),
      lunaLocalPort: int.parse(_lunaLocalPort.text),
      openListPort: int.parse(_openListPort.text),
      openListLocalPort: int.parse(_openListLocalPort.text),
      shareBandwidthMbps: _shareMbps,
      manualLanBase: lanBase.isEmpty ? null : Uri.parse(lanBase),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSaved(network);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final tunnel = _tunnelEnabled;
    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionLabel('OpenP2P', first: true),
          TextFormField(
            controller: _token,
            obscureText: _obscureToken,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d\s]')),
            ],
            validator: _validateToken,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'OpenP2P token',
              helperText: '可以不填：只在家里局域网用的话留空',
              helperMaxLines: 2,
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
          // 填了 token 才问节点名、共享带宽：没用上隧道的人不必面对这些
          AnimatedSize(
            duration: AppMotion.of(context, AppMotion.swap),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: tunnel
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: fieldGap),
                      TextFormField(
                        controller: _nodeName,
                        autocorrect: false,
                        textCapitalization: TextCapitalization.none,
                        validator: _validateNodeName,
                        decoration: const InputDecoration(
                          labelText: '这台设备的节点名',
                          helperText: '设备型号加 4 位随机，可以改',
                        ),
                      ),
                      const SizedBox(height: fieldGap),
                      TextFormField(
                        controller: _homeNode,
                        autocorrect: false,
                        textCapitalization: TextCapitalization.none,
                        validator: _validateHomeNode,
                        decoration: const InputDecoration(
                          labelText: '家里服务器的节点名',
                        ),
                      ),
                      const SizedBox(height: fieldGap),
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
                            : (value) => setState(
                                () => _shareMbps = value ?? _shareMbps,
                              ),
                      ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          const SectionLabel('Emby'),
          TextFormField(
            controller: _embyPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: '家里 Emby 的端口',
              helperText: 'Emby 网页端用的端口',
            ),
          ),
          const SizedBox(height: fieldGap),
          TextFormField(
            controller: _localPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: 'Emby 本机转发端口',
              helperText: '隧道在本机监听的端口，一般不用改',
            ),
          ),
          const SizedBox(height: fieldGap),
          TextFormField(
            controller: _lanBase,
            autocorrect: false,
            textCapitalization: TextCapitalization.none,
            keyboardType: TextInputType.url,
            validator: _validateLanBase,
            decoration: const InputDecoration(
              labelText: '家里 Emby 的局域网地址',
              helperText: '可不填：自动发现；路由器换了地址时填上更快',
            ),
          ),
          const SectionLabel('LunaTV'),
          TextFormField(
            controller: _lunaPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: '家里 LunaTV 的端口',
              helperText: '与 Emby 同机的 LunaTV',
            ),
          ),
          const SizedBox(height: fieldGap),
          TextFormField(
            controller: _lunaLocalPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: 'LunaTV 本机转发端口',
              helperText: '隧道在本机监听的端口，一般不用改',
            ),
          ),
          const SectionLabel('OpenList'),
          TextFormField(
            controller: _openListPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: '家里 OpenList 的端口',
              helperText: '和 OpenListPlayer 共用隧道时用得上，默认 5244',
            ),
          ),
          const SizedBox(height: fieldGap),
          TextFormField(
            controller: _openListLocalPort,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validatePort,
            decoration: const InputDecoration(
              labelText: 'OpenList 本机转发端口',
              helperText: '和 OpenListPlayer 的默认值一致，先用先建',
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined, size: 18),
            label: Text(widget.saveLabel),
          ),
          if (error != null) ...[
            const SizedBox(height: 16),
            Text(
              error,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.palette.bad),
            ),
          ],
        ],
      ),
    );
  }
}
