import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'category_grid_screen.dart';
import 'tags_list_screen.dart';
import 'search_grid_screen.dart';
import 'artists_list_screen.dart';
import '../utils/search_history_helper.dart';

class ExploreTab extends StatefulWidget {
  static final GlobalKey searchBarKey = GlobalKey();
  static final GlobalKey modulesKey = GlobalKey();

  const ExploreTab({super.key});

  @override
  State<ExploreTab> createState() => _ExploreTabState();
}

class _ExploreTabState extends State<ExploreTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final TextEditingController _searchController = TextEditingController();
  List<String> _historyList = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final list = await SearchHistoryHelper.getHistory();
    if (mounted) {
      setState(() {
        _historyList = list;
      });
    }
  }

  void _handleSearch(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return;
    FocusScope.of(context).unfocus();
    await SearchHistoryHelper.addHistory(cleanQuery);
    _loadHistory();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SearchGridScreen(query: cleanQuery),
      ),
    ).then((_) => _loadHistory());
  }

  Future<void> _removeHistoryItem(String item) async {
    await SearchHistoryHelper.removeHistory(item);
    _loadHistory();
  }

  Future<void> _clearAllHistory() async {
    await SearchHistoryHelper.clearHistory();
    _loadHistory();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8.0, 24.0, 8.0, 120.0), // Room for bottom floating bar
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header title
              Text(
                '探索灵感',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8.0),
              Text(
                '搜你所想，探索更精彩的二次元世界',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 24.0),

              // Search Bar
              Container(
                key: ExploreTab.searchBarKey,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(20.0),
                  border: Border.all(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                  ),
                ),
                child: TextField(
                  controller: _searchController,
                  onSubmitted: _handleSearch,
                  textInputAction: TextInputAction.search,
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    hintText: '搜索插画、画师、标签...',
                    hintStyle: TextStyle(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: () {
                              setState(() {
                                _searchController.clear();
                              });
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20.0,
                      vertical: 16.0,
                    ),
                  ),
                  onChanged: (val) {
                    setState(() {});
                  },
                ),
              ),

              // Search History Section
              if (_historyList.isNotEmpty) ...[
                const SizedBox(height: 18.0),
                _buildSearchHistorySection(theme),
                const SizedBox(height: 12.0),
              ] else
                const SizedBox(height: 32.0),

              // Modules Header
              Text(
                '精选模块',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12.0),

              Column(
                key: ExploreTab.modulesKey,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pixiv Categories Card
              _buildCategoryCard(
                title: 'Pixiv 分类',
                subtitle: '浏览精心编排的 Pixiv 优质插画集',
                icon: const FaIcon(
                  FontAwesomeIcons.pixiv,
                  size: 32,
                  color: Colors.white,
                ),
                startColor: const Color(0xFF0052D4),
                endColor: const Color(0xFF4364F7),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const CategoryGridScreen(
                        categoryCode: 'pixiv',
                        title: 'Pixiv 精选分类',
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10.0),

              // Twitter Categories Card
              _buildCategoryCard(
                title: 'Twitter 分类',
                subtitle: '跟随推特画师足迹，品味先锋画风',
                icon: const FaIcon(
                  FontAwesomeIcons.squareTwitter,
                  size: 32,
                  color: Colors.white,
                ),
                startColor: const Color(0xFF1c92d2),
                endColor: const Color(0xFF06B6D4),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const CategoryGridScreen(
                        categoryCode: 'twitter',
                        title: 'Twitter 精选分类',
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10.0),

              // Tag Cloud Card
              _buildCategoryCard(
                title: '热门标签云',
                subtitle: '从错综复杂的二次元属性云端发现美好',
                icon: const Icon(
                  Icons.cloud_circle_rounded,
                  size: 34,
                  color: Colors.white,
                ),
                startColor: const Color(0xFF10B981),
                endColor: const Color(0xFF12FFF7),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const TagsListScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10.0),

              // Artist Library Card
              _buildCategoryCard(
                title: '画师库',
                subtitle: '汇聚 Pixiv 与 Twitter 知名画师及其收录作品',
                icon: const Icon(
                  Icons.palette_rounded,
                  size: 34,
                  color: Colors.white,
                ),
                startColor: const Color(0xFF8A2387),
                endColor: const Color(0xFFE94057),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const ArtistsListScreen(),
                    ),
                  );
                },
              ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

  Widget _buildCategoryCard({
    required String title,
    required String subtitle,
    required Widget icon,
    required Color startColor,
    required Color endColor,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: 92,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18.0),
        gradient: LinearGradient(
          colors: [
            startColor.withValues(alpha: isDark ? 0.35 : 0.85),
            endColor.withValues(alpha: isDark ? 0.20 : 0.70),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: startColor.withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.2),
          width: 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18.0),
          splashColor: Colors.white.withValues(alpha: 0.15),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: Row(
              children: [
                // Icon Section
                SizedBox(
                  width: 40,
                  child: Center(child: icon),
                ),
                const SizedBox(width: 14.0),
                
                // Text Section
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2.0),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                
                // Arrow
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchHistorySection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  '搜索历史',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
            IconButton(
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
              tooltip: '清空历史记录',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () => _showClearConfirmDialog(theme),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: _historyList.map((item) {
            return Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(16.0),
                border: Border.all(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: theme.colorScheme.shadow.withValues(alpha: 0.03),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16.0),
                  onTap: () {
                    _searchController.text = item;
                    _handleSearch(item);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 6.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item,
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => _removeHistoryItem(item),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  void _showClearConfirmDialog(ThemeData theme) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: theme.colorScheme.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('清空搜索历史', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: const Text('确认要清空所有的最近搜索记录吗？', style: TextStyle(fontSize: 14)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('取消', style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6))),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () {
                Navigator.pop(context);
                _clearAllHistory();
              },
              child: const Text('清空'),
            ),
          ],
        );
      },
    );
  }
}
