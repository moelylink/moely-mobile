import 'package:flutter/material.dart';
import '../models/image_item.dart';
import '../services/html_parser_service.dart';
import '../widgets/auto_scrolling_text.dart';
import '../widgets/moely_waterfall_view.dart';
import '../utils/search_history_helper.dart';

class SearchGridScreen extends StatefulWidget {
  final String query;

  const SearchGridScreen({
    super.key,
    required this.query,
  });

  @override
  State<SearchGridScreen> createState() => _SearchGridScreenState();
}

class _SearchGridScreenState extends State<SearchGridScreen> {
  final List<MoelyImage> _images = [];
  final List<MoelyImage> _allFetchedImages = [];
  final List<MoelyImage> _filteredImages = [];
  
  late String _currentQuery;
  late TextEditingController _searchController;
  
  bool _isLoadingInitial = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _hasError = false;

  // Filter & Sorting state
  String _selectedPlatform = 'all'; // 'all', 'pixiv', 'twitter'
  String _selectedSort = 'relevance'; // 'relevance', 'id_desc', 'id_asc', 'artist'

  bool get _hasActiveFilters => _selectedPlatform != 'all' || _selectedSort != 'relevance';

  String get _displaySearchTitle {
    final q = _currentQuery.trim();
    if (q.isEmpty) {
      return '搜索美图';
    }
    if (q.startsWith('搜索：') || q.startsWith('搜索:')) {
      return q;
    }
    return '搜索：$q';
  }

  @override
  void initState() {
    super.initState();
    _currentQuery = widget.query;
    _searchController = TextEditingController(text: _currentQuery);
    SearchHistoryHelper.addHistory(_currentQuery);
    _fetchInitialImages();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchInitialImages() async {
    setState(() {
      _isLoadingInitial = true;
      _hasError = false;
      _images.clear();
      _allFetchedImages.clear();
      _filteredImages.clear();
      _hasMore = true;
    });

    try {
      final items = await HtmlParserService.fetchSearchImages(_currentQuery, 1, limit: 100);
      if (mounted) {
        _allFetchedImages.addAll(items);
        _applyFilterAndSort();
        setState(() {
          _isLoadingInitial = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingInitial = false;
          _hasError = true;
        });
      }
    }
  }

  void _applyFilterAndSort() {
    var list = List<MoelyImage>.from(_allFetchedImages);

    // 1. Platform Filter
    if (_selectedPlatform == 'pixiv') {
      list = list.where((img) => img.category.toLowerCase().contains('pixiv')).toList();
    } else if (_selectedPlatform == 'twitter') {
      list = list.where((img) => img.category.toLowerCase().contains('twitter')).toList();
    }

    // 2. Sort Order
    if (_selectedSort == 'id_desc') {
      list.sort((a, b) {
        final idA = int.tryParse(a.id) ?? 0;
        final idB = int.tryParse(b.id) ?? 0;
        return idB.compareTo(idA);
      });
    } else if (_selectedSort == 'id_asc') {
      list.sort((a, b) {
        final idA = int.tryParse(a.id) ?? 0;
        final idB = int.tryParse(b.id) ?? 0;
        return idA.compareTo(idB);
      });
    } else if (_selectedSort == 'artist') {
      list.sort((a, b) => a.user.toLowerCase().compareTo(b.user.toLowerCase()));
    }

    _filteredImages.clear();
    _filteredImages.addAll(list);

    _images.clear();
    final initialBatch = _filteredImages.take(20).toList();
    _images.addAll(initialBatch);
    _hasMore = _filteredImages.length > _images.length;
  }

  void _fetchMoreImages() {
    if (_isLoadingMore || !_hasMore) return;

    setState(() {
      _isLoadingMore = true;
    });

    Future.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final currentLen = _images.length;
      final nextBatch = _filteredImages.skip(currentLen).take(20).toList();

      setState(() {
        _images.addAll(nextBatch);
        _isLoadingMore = false;
        if (_images.length >= _filteredImages.length) {
          _hasMore = false;
        }
      });
    });
  }

  void _performNewSearch(String query) {
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) return;

    SearchHistoryHelper.addHistory(cleanQ);

    setState(() {
      _currentQuery = cleanQ;
    });
    _fetchInitialImages();
  }

  void _showFilterBottomSheet() {
    final theme = Theme.of(context);
    String tempPlatform = _selectedPlatform;
    String tempSort = _selectedSort;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (bottomSheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Handle Bar
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Title
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '筛选与排序',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setModalState(() {
                              tempPlatform = 'all';
                              tempSort = 'relevance';
                            });
                          },
                          child: const Text('重置'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Section 1: Platform
                    Text(
                      '平台来源',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        _buildFilterChip(
                          theme: theme,
                          label: '全部平台',
                          isSelected: tempPlatform == 'all',
                          onSelected: () => setModalState(() => tempPlatform = 'all'),
                        ),
                        _buildFilterChip(
                          theme: theme,
                          label: 'Pixiv 插画',
                          isSelected: tempPlatform == 'pixiv',
                          onSelected: () => setModalState(() => tempPlatform = 'pixiv'),
                        ),
                        _buildFilterChip(
                          theme: theme,
                          label: 'Twitter 插画',
                          isSelected: tempPlatform == 'twitter',
                          onSelected: () => setModalState(() => tempPlatform = 'twitter'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Section 2: Sorting
                    Text(
                      '排序规则',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildFilterChip(
                          theme: theme,
                          label: '默认相关度',
                          isSelected: tempSort == 'relevance',
                          onSelected: () => setModalState(() => tempSort = 'relevance'),
                        ),
                        _buildFilterChip(
                          theme: theme,
                          label: '最新收录 (ID降序)',
                          isSelected: tempSort == 'id_desc',
                          onSelected: () => setModalState(() => tempSort = 'id_desc'),
                        ),
                        _buildFilterChip(
                          theme: theme,
                          label: '最早收录 (ID升序)',
                          isSelected: tempSort == 'id_asc',
                          onSelected: () => setModalState(() => tempSort = 'id_asc'),
                        ),
                        _buildFilterChip(
                          theme: theme,
                          label: '画师名称 (A-Z)',
                          isSelected: tempSort == 'artist',
                          onSelected: () => setModalState(() => tempSort = 'artist'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),

                    // Confirm Action Button
                    FilledButton(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () {
                        Navigator.pop(bottomSheetContext);
                        setState(() {
                          _selectedPlatform = tempPlatform;
                          _selectedSort = tempSort;
                          _applyFilterAndSort();
                        });
                      },
                      child: const Text('应用筛选', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildFilterChip({
    required ThemeData theme,
    required String label,
    required bool isSelected,
    required VoidCallback onSelected,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelected(),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
      ),
      selectedColor: theme.colorScheme.primary,
      backgroundColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurface.withValues(alpha: 0.12),
        ),
      ),
    );
  }

  Widget _buildActiveFilterBar(ThemeData theme) {
    if (!_hasActiveFilters) return const SizedBox.shrink();

    String platformText = '';
    if (_selectedPlatform == 'pixiv') platformText = '来源: Pixiv';
    if (_selectedPlatform == 'twitter') platformText = '来源: Twitter';

    String sortText = '';
    if (_selectedSort == 'id_desc') sortText = '排序: 最新收录';
    if (_selectedSort == 'id_asc') sortText = '排序: 最早收录';
    if (_selectedSort == 'artist') sortText = '排序: 画师名称';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              children: [
                if (platformText.isNotEmpty)
                  InputChip(
                    label: Text(platformText, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () {
                      setState(() {
                        _selectedPlatform = 'all';
                        _applyFilterAndSort();
                      });
                    },
                  ),
                if (sortText.isNotEmpty)
                  InputChip(
                    label: Text(sortText, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () {
                      setState(() {
                        _selectedSort = 'relevance';
                        _applyFilterAndSort();
                      });
                    },
                  ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () {
              setState(() {
                _selectedPlatform = 'all';
                _selectedSort = 'relevance';
                _applyFilterAndSort();
              });
            },
            child: const Text('重置', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: SizedBox(
          height: 28,
          child: AutoScrollingText(
            text: _displaySearchTitle,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: theme.colorScheme.onSurface,
            ),
            centerWhenNoScroll: true,
          ),
        ),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: Icon(
                  Icons.tune_rounded,
                  color: _hasActiveFilters ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                ),
                tooltip: '筛选与排序',
                onPressed: _showFilterBottomSheet,
              ),
              if (_hasActiveFilters)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchInitialImages,
          ),
        ],
      ),
      body: Column(
        children: [
          // Top Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                ),
              ),
              child: Center(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  textAlignVertical: TextAlignVertical.center,
                  onSubmitted: _performNewSearch,
                  decoration: InputDecoration(
                    hintText: '输入关键词搜索插画...',
                    hintStyle: TextStyle(
                      fontSize: 14,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 20),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ),

          // Active filter tags row
          _buildActiveFilterBar(theme),

          // Main Waterfall Result View
          Expanded(
            child: MoelyWaterfallView(
              images: _images,
              currentPage: 1,
              totalPages: 1,
              isLoading: _isLoadingInitial,
              isLoadingMore: _isLoadingMore,
              hasError: _hasError,
              onRefresh: _fetchInitialImages,
              onLoadMore: _fetchMoreImages,
              heroPrefix: 'search',
              emptyWidget: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.search_off_rounded,
                      size: 48,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _hasActiveFilters ? '当前筛选条件下没有匹配的结果' : '没有找到相关搜索结果',
                      style: TextStyle(
                        fontSize: 14,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                    if (_hasActiveFilters) ...[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _selectedPlatform = 'all';
                            _selectedSort = 'relevance';
                            _applyFilterAndSort();
                          });
                        },
                        child: const Text('重置筛选条件'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
