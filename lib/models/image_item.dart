class MoelyImage {
  final String id;
  final String? title;
  final String user;
  final String category;
  final String urls;
  final String? total;

  MoelyImage({
    required this.id,
    this.title,
    required this.user,
    required this.category,
    required this.urls,
    this.total,
  });

  /// Display title with fallback to ID when title is absent
  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) {
      return t;
    }
    return 'ID: $id';
  }

  /// Dynamically strips any leading '@' symbol to avoid UI duplication
  String get cleanUser {
    if (user.startsWith('@')) {
      return user.substring(1).trim();
    }
    return user.trim();
  }

  factory MoelyImage.fromJson(Map<String, dynamic> json) {
    final rawTitle = json['title']?.toString().trim();
    return MoelyImage(
      id: json['id']?.toString() ?? '',
      title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : null,
      user: json['user']?.toString() ?? 'Unknown',
      category: json['category']?.toString() ?? 'Other',
      urls: json['urls']?.toString() ?? '',
      total: json['total']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (title != null && title!.isNotEmpty) 'title': title,
      'user': user,
      'category': category,
      'urls': urls,
      if (total != null) 'total': total,
    };
  }
}
