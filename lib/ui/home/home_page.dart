import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/connection/home_link.dart';
import '../../core/emby/device_profile.dart';
import '../../core/emby/emby_client.dart';
import '../../core/emby/emby_models.dart';
import '../../playback/playback_request.dart';
import '../../providers.dart';
import '../connection/link_status.dart';
import '../dev/player_test_page.dart';
import '../error_text.dart';
import '../setup/emby_login_form.dart';
import '../widgets.dart';

/// 试播用的画质选择。「自动」按走的路定：局域网原画，远程 720p。
enum QualityChoice { auto, original, p720, p1080p }

String _qualityLabel(QualityChoice choice) => switch (choice) {
  QualityChoice.auto => '自动（局域网原画，远程 720p）',
  QualityChoice.original => '原画',
  QualityChoice.p720 => '720p',
  QualityChoice.p1080p => '1080p',
};

EmbyQualityPreset _presetFor(QualityChoice choice, LinkState link) =>
    switch (choice) {
      QualityChoice.auto =>
        link.path == HomePath.lan
            ? EmbyQualityPreset.original
            : EmbyQualityPreset.remote720p,
      QualityChoice.original => EmbyQualityPreset.original,
      QualityChoice.p720 => EmbyQualityPreset.remote720p,
      QualityChoice.p1080p => EmbyQualityPreset.remote1080p,
    };

class _QualityChoiceNotifier extends Notifier<QualityChoice> {
  @override
  QualityChoice build() => QualityChoice.auto;

  void set(QualityChoice choice) => state = choice;
}

final _qualityChoiceProvider =
    NotifierProvider<_QualityChoiceNotifier, QualityChoice>(
      _QualityChoiceNotifier.new,
    );

/// 试播片单：电影库里的前 30 部。地址或登录态变了就重新取。
///
/// M1 的临时物：正式的媒体库浏览在 M2，这里只用来验证「连上之后能点开播」。
final _moviesProvider = FutureProvider<List<EmbyItem>>((ref) async {
  final base = ref.watch(homeLinkProvider.select((s) => s.base));
  final userId = ref.watch(
    appSettingsProvider.select((s) => s.account?.userId),
  );
  if (base == null || userId == null) return const [];
  return ref
      .read(embyApiProvider)
      .run((client) => _fetchMovies(client, userId));
});

Future<List<EmbyItem>> _fetchMovies(EmbyClient client, String userId) async {
  final views = await client.getViews(userId);
  EmbyLibrary? movies;
  for (final view in views) {
    if (view.isMovies) {
      movies = view;
      break;
    }
  }
  final result = await client.getItems(
    userId: userId,
    parentId: movies?.id,
    recursive: true,
    includeItemTypes: [EmbyItemType.movie],
    limit: 30,
  );
  return result.items
      .where((item) => item.type.isVideo)
      .toList(growable: false);
}

/// 首页：连没连上、走哪条路；连上之后给一个可以点开试播的片单。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  /// 正在准备播放请求（向服务器要播放地址）时记下是哪一部，避免连点。
  String? _preparing;

  Future<void> _play(EmbyItem item) async {
    if (_preparing != null) return;
    final api = ref.read(embyApiProvider);
    final dio = ref.read(dioProvider);
    final account = ref.read(appSettingsProvider).account;
    if (account == null) return;
    final quality = _presetFor(
      ref.read(_qualityChoiceProvider),
      ref.read(homeLinkProvider),
    );
    setState(() => _preparing = item.id);
    try {
      final request = await api.run(
        (client) => requestPlayback(
          client: client,
          userId: account.userId,
          item: item,
          quality: quality,
          dio: dio,
          onNote: (note) => debugPrint('[home] $note'),
        ),
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlayerTestPage(request: request),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打不开「${item.name}」：${describeError(e)}')),
      );
    } finally {
      if (mounted) setState(() => _preparing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(homeLinkProvider);
    final account = ref.watch(appSettingsProvider.select((s) => s.account));
    final movies = ref.watch(_moviesProvider);
    final choice = ref.watch(_qualityChoiceProvider);
    final theme = Theme.of(context);
    final client = ref.read(embyApiProvider).client;

    final Widget list;
    if (account == null) {
      list = SliverToBoxAdapter(
        child: InsetSectionCard(
          title: '登录 Emby',
          child: EmbyLoginForm(
            onLoggedIn: () => ref.invalidate(_moviesProvider),
          ),
        ),
      );
    } else if (!link.isOnline) {
      list = SliverToBoxAdapter(
        child: ErrorRetryView(
          message: link.detail.isEmpty ? '正在连接家里服务器…' : link.detail,
          onRetry: () => ref.read(homeLinkProvider.notifier).refresh(),
        ),
      );
    } else {
      list = switch (movies) {
        AsyncData(:final value) when value.isEmpty => const SliverToBoxAdapter(
          child: ErrorRetryView(message: '服务器上没有找到电影', compact: true),
        ),
        AsyncData(:final value) => SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 110,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.46,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => _MovieTile(
                item: value[index],
                client: client,
                preparing: _preparing == value[index].id,
                onTap: () => _play(value[index]),
              ),
              childCount: value.length,
            ),
          ),
        ),
        AsyncError(:final error) => SliverToBoxAdapter(
          child: ErrorRetryView(
            message: describeError(error),
            onRetry: () => ref.invalidate(_moviesProvider),
          ),
        ),
        _ => const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
      };
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('EmbyPlayer'),
        actions: [
          PopupMenuButton<QualityChoice>(
            tooltip: '画质',
            initialValue: choice,
            onSelected: ref.read(_qualityChoiceProvider.notifier).set,
            itemBuilder: (_) => [
              for (final value in QualityChoice.values)
                PopupMenuItem(value: value, child: Text(_qualityLabel(value))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.high_quality_outlined, size: 22),
                  const SizedBox(width: 6),
                  Text(
                    choice == QualityChoice.auto ? '自动' : _qualityLabel(choice),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverToBoxAdapter(child: const LinkStatusCard()),
          ),
          if (account != null && link.isOnline) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(
                  children: [
                    Text(
                      '电影',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '试播',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          list,
        ],
      ),
    );
  }
}

class _MovieTile extends StatelessWidget {
  const _MovieTile({
    required this.item,
    required this.client,
    required this.preparing,
    required this.onTap,
  });

  final EmbyItem item;
  final EmbyClient? client;
  final bool preparing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final client = this.client;
    final tag = item.primaryImageTag;
    final url = client == null || tag == null
        ? null
        : client.imageUrl(item.id, maxWidth: 360, tag: tag);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: preparing ? null : onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                    ),
                    child: Center(
                      child: Icon(
                        Icons.movie_outlined,
                        color: theme.colorScheme.onSurfaceVariant,
                        size: 32,
                      ),
                    ),
                  ),
                  if (url != null)
                    Image.network(
                      url.toString(),
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  if (preparing)
                    const ColoredBox(
                      color: Color(0x88000000),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall,
          ),
          if (item.productionYear case final int year)
            Text(
              '$year',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
