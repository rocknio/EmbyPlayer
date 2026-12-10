import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../providers.dart';
import '../app_theme.dart';

/// 观看模式里 WebView 的组装口。真实现是 [EmbyWebView]；
/// 测试里换成不碰平台通道的假实现。
typedef ViewingWebViewFactory = ViewingWebView Function(
  Uri base,
  ViewingWebViewCallbacks callbacks,
);

final viewingWebViewFactoryProvider = Provider<ViewingWebViewFactory>(
  (_) =>
      (base, callbacks) => EmbyWebView(base, callbacks),
);

/// 网页那一侧向页面汇报的回调。
class ViewingWebViewCallbacks {
  const ViewingWebViewCallbacks({
    required this.onLoaded,
    required this.onFailed,
    required this.onEnterFullscreen,
    required this.onExitFullscreen,
  });

  /// 首屏加载结束。出错时也会来（onPageFinished 在失败后照样触发）。
  final void Function() onLoaded;

  /// 主文档加载失败（隧道断了、地址不通）。只报主文档，子资源的错忽略。
  final void Function(String message) onFailed;

  /// 网页请求 HTML5 全屏（网页端的视频全屏）：把给到的 View 铺满页面。
  final void Function(Widget fullscreen) onEnterFullscreen;

  /// 网页退出全屏：收掉铺满的那个 View。
  final void Function() onExitFullscreen;
}

/// 观看模式托管的那个网页。页面只依赖这里的方法，真实现是 [EmbyWebView]。
abstract class ViewingWebView {
  /// 铺满页面的网页本体。
  Widget build(BuildContext context);

  /// 网页里还有可退的历史吗（返回键先退网页历史，退完才退出观看模式）。
  Future<bool> canGoBack();

  /// 网页当前的地址；返回键靠它判断网页有没有真的后退。
  Future<String?> currentUrl();

  Future<void> goBack();

  /// 重载当前页（首屏失败后的重试）。
  Future<void> reload();

  /// 让网页退出 HTML5 全屏（返回键在全屏时先退全屏）。
  Future<void> exitFullscreen();

  void dispose();
}

/// 用 webview_flutter 承载服务的网页端。
class EmbyWebView implements ViewingWebView {
  EmbyWebView(this._base, this._callbacks) {
    _controller =
        WebViewController.fromPlatformCreationParams(
            const PlatformWebViewControllerCreationParams(),
          )
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageFinished: (_) => _callbacks.onLoaded(),
              onWebResourceError: (error) {
                if (error.isForMainFrame != true) return;
                _callbacks.onFailed(error.description);
              },
              // 网页端基本都是同源跳转；别的协议（mailto:、intent:）在
              // WebView 里只会变成一张报错页，拦掉
              onNavigationRequest: (request) {
                final uri = Uri.tryParse(request.url);
                final scheme = uri?.scheme;
                return (scheme == 'http' || scheme == 'https')
                    ? NavigationDecision.navigate
                    : NavigationDecision.prevent;
              },
            ),
          );
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      // 网页里的「继续观看」不用再点一下播放键
      platform.setMediaPlaybackRequiresUserGesture(false);
      // 视频全屏走 HTML5 Fullscreen API，WebView 默认不接 onShowCustomView，
      // 不注册的话网页端的全屏按钮没反应
      platform.setCustomWidgetCallbacks(
        onShowCustomWidget: (view, onHidden) {
          _dismissFullscreen = onHidden;
          _callbacks.onEnterFullscreen(view);
        },
        onHideCustomWidget: () {
          _dismissFullscreen = null;
          _callbacks.onExitFullscreen();
        },
      );
    }
    _controller.loadRequest(_base);
  }

  final Uri _base;
  final ViewingWebViewCallbacks _callbacks;

  late final WebViewController _controller;
  late final Widget _widget = WebViewWidget(controller: _controller);

  /// 退出网页全屏时通知 WebView 用的回调；不在全屏时为 null。
  void Function()? _dismissFullscreen;

  @override
  Widget build(BuildContext context) => _widget;

  @override
  Future<bool> canGoBack() => _controller.canGoBack();

  @override
  Future<String?> currentUrl() => _controller.currentUrl();

  @override
  Future<void> goBack() => _controller.goBack();

  @override
  Future<void> reload() => _controller.reload();

  @override
  Future<void> exitFullscreen() async {
    _callbacks.onExitFullscreen();
    _dismissFullscreen?.call();
    _dismissFullscreen = null;
  }

  @override
  void dispose() {
    _dismissFullscreen?.call();
    _dismissFullscreen = null;
  }
}

/// 把 WebView 的加载错误翻成「原因 + 怎么修」。翻不出来的笼统说一句，
/// 原始错误码由界面另行显示（自己排查时用得上）。
({String cause, String hint}) explainLoadFailure(String message) {
  const known = <({String code, String cause, String hint})>[
    (
      code: 'ERR_CONNECTION_REFUSED',
      cause: '服务没有响应',
      hint: '确认它在运行，端口和设置里填的一致',
    ),
    (
      code: 'ERR_CONNECTION_TIMED_OUT',
      cause: '连接超时',
      hint: '网络不稳定，或者隧道还没就绪，稍后重试',
    ),
    (code: 'ERR_TIMED_OUT', cause: '连接超时', hint: '网络不稳定，或者隧道还没就绪，稍后重试'),
    (code: 'ERR_INTERNET_DISCONNECTED', cause: '手机没有网络', hint: '先恢复网络再重试'),
    (code: 'ERR_NETWORK_ACCESS_DENIED', cause: '手机没有网络', hint: '先恢复网络再重试'),
    (code: 'ERR_ADDRESS_UNREACHABLE', cause: '网络不通', hint: '回到连接页能看到隧道的实时状态'),
    (code: 'ERR_NAME_NOT_RESOLVED', cause: '地址解析不了', hint: '检查设置里填的局域网地址'),
    (
      code: 'ERR_CONNECTION_RESET',
      cause: '连接被重置',
      hint: '稍后重试；反复出现就看看家里的服务是否正常',
    ),
    (
      code: 'ERR_SSL_PROTOCOL_ERROR',
      cause: '证书或协议不对',
      hint: '家里服务一般是 http，检查地址有没有多写一个 s',
    ),
  ];
  for (final entry in known) {
    if (message.contains(entry.code)) {
      return (cause: entry.cause, hint: entry.hint);
    }
  }
  return (cause: '页面没加载出来', hint: '可以重试，或者回到连接页看看隧道的实时状态');
}

/// 观看模式：全屏内嵌浏览器里跑服务的网页端。媒体浏览、播放、字幕全在网页里。
///
/// 进来时把选路 pin 住（播放期间不切局域网，见 [HomeLink.pin]）并隐藏系统栏。
/// 返回键逐级退网页；网页退到顶了再按返回才退出观看模式，回到连接页。
class ViewingPage extends ConsumerStatefulWidget {
  const ViewingPage({super.key, required this.base, required this.title});

  /// 加载哪个地址（进入时选路的结果：局域网或隧道）。
  final Uri base;

  /// 服务的名字（Emby / LunaTV），用在加载和打不开的文案里。
  final String title;

  @override
  ConsumerState<ViewingPage> createState() => _ViewingPageState();
}

class _ViewingPageState extends ConsumerState<ViewingPage> {
  /// dispose 里不能用 ref（Riverpod 的限制）：退出时要解除 pin 的那个对象先抓在手里。
  late final HomeLinkNotifier _link;

  late final ViewingWebView _webView;

  /// 首屏还没加载完。
  bool _loading = true;

  /// 首屏失败的说明；null 表示没失败。
  String? _error;

  /// 网页全屏时铺满页面的那个 View。
  Widget? _fullscreen;

  /// 正在等一次网页后退落地：这期间再按返回不重复处理。
  bool _settlingBack = false;

  @override
  void initState() {
    super.initState();
    // 沉浸全屏：状态栏、导航栏都藏起来，网页就是整个屏幕
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // 观看期间固定走当前的路，免得选路切到局域网把播放打断
    _link = ref.read(homeLinkProvider.notifier);
    _link.pin(this);
    _webView = ref.read(viewingWebViewFactoryProvider)(
      widget.base,
      ViewingWebViewCallbacks(
        onLoaded: _onLoaded,
        onFailed: _onFailed,
        onEnterFullscreen: (view) {
          if (mounted) setState(() => _fullscreen = view);
        },
        onExitFullscreen: () {
          if (mounted && _fullscreen != null)
            setState(() => _fullscreen = null);
        },
      ),
    );
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _link.unpin(this);
    _webView.dispose();
    super.dispose();
  }

  void _onLoaded() {
    if (mounted) setState(() => _loading = false);
  }

  void _onFailed(String message) {
    if (mounted) {
      setState(() {
        _loading = false;
        _error = message;
      });
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _loading = true;
    });
    _webView.reload();
  }

  void _leave() {
    if (mounted) Navigator.of(context).pop();
  }

  /// 返回键：全屏中先退全屏；加载中或打不开时直接退出；网页还能退就退网页；
  /// 网页已经在它的最顶层了，退出观看模式。
  ///
  /// 「到顶了」不能只看能不能后退：Emby 网页端是单页应用，启动时的跳转会留下
  /// 历史记录，首页上按返回键网页原地不动——只看 canGoBack 就永远退不出去。
  /// 所以按一下之后看地址有没有变：没变就是到顶了。
  Future<void> _onPopInvoked(bool didPop, Object? result) async {
    if (didPop || _settlingBack) return;
    if (_fullscreen != null) {
      await _webView.exitFullscreen();
      return;
    }
    // 加载中和打不开时没有网页历史可退，返回键就是取消
    if (_loading || _error != null) {
      _leave();
      return;
    }
    if (!await _webView.canGoBack()) {
      _leave();
      return;
    }
    final before = await _webView.currentUrl();
    _settlingBack = true;
    await _webView.goBack();
    // 给网页一点时间把后退落实：单页应用改地址是同步的，整页加载也就几十毫秒
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _settlingBack = false;
    if (!mounted) return;
    final moved = await _webView.currentUrl() != before;
    if (!moved) _leave();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _webView.build(context),
            // 盖在网页上的那一层：加载中、打不开；都不占了就淡出
            AnimatedSwitcher(
              duration: AppMotion.of(context, AppMotion.overlay),
              child: _cover(),
            ),
            if (_fullscreen case final Widget view)
              Positioned.fill(child: view),
          ],
        ),
      ),
    );
  }

  Widget _cover() {
    if (_error case final String message) return _errorCover(message);
    if (_loading) return _loadingCover();
    return const SizedBox.shrink(key: ValueKey('ready'));
  }

  /// 遮罩的版心：文字居中，按钮通栏到底边——和向导、设置页的主按钮同一个样子。
  Widget _coverFrame({Key? key, required List<Widget> children}) {
    final theme = Theme.of(context);
    return ColoredBox(
      key: key,
      color: context.palette.bg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: DefaultTextStyle.merge(
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _loadingCover() {
    final theme = Theme.of(context);
    final palette = context.palette;
    return _coverFrame(
      key: const ValueKey('loading'),
      children: [
        const Center(
          child: SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
        const SizedBox(height: 20),
        Text('正在打开 ${widget.title}…', style: theme.textTheme.bodyLarge),
        const SizedBox(height: 8),
        Text('打开后按返回键可以回到连接页', style: TextStyle(color: palette.muted)),
        const SizedBox(height: 24),
        // 隧道慢的时候不必干等：加载中就能取消
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: _leave,
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _errorCover(String message) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final failure = explainLoadFailure(message);
    return _coverFrame(
      key: const ValueKey('error'),
      children: [
        Center(child: Icon(Icons.cloud_off, size: 40, color: palette.muted)),
        const SizedBox(height: 16),
        Text('打不开 ${widget.title}', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          '${failure.cause}。${failure.hint}',
          style: TextStyle(color: palette.muted),
        ),
        const SizedBox(height: 4),
        // 原始错误码留着：自己排查时用得上
        Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _retry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('重试'),
        ),
        const SizedBox(height: 4),
        // 重试解决不了的时候（隧道断了、地址填错）回到连接页看状态、改设置
        TextButton(onPressed: _leave, child: const Text('返回连接页')),
      ],
    );
  }
}
