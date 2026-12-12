class RelatedWork {
  final String id;
  final String title;
  final String thumb;
  final String artist;
  final String category;
  final int score;

  const RelatedWork({
    required this.id,
    required this.title,
    required this.thumb,
    required this.artist,
    this.category = 'Other',
    required this.score,
  });

  factory RelatedWork.fromJson(Map<String, dynamic> json) {
    return RelatedWork(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      thumb: json['thumb']?.toString() ?? '',
      artist: json['artist']?.toString() ?? '',
      category: json['category']?.toString() ?? 'Other',
      score: (json['score'] is num)
          ? (json['score'] as num).toInt()
          : int.tryParse(json['score']?.toString() ?? '') ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'thumb': thumb,
      'artist': artist,
      'category': category,
      'score': score,
    };
  }
}

class ImageDetails {
  final String id;
  final String title;
  final String resolution;
  final List<String> tags;
  final String sourceUrl;
  final String downloadUrl; // First high-res download URL
  final List<String> downloadUrls; // All high-res download URLs (for multi-image)
  final List<String> previewUrls; // All medium-res preview URLs (for multi-image)
  final List<String> starUrls; // Image URLs extracted from addStar(...) buttons
  final String description; // Description parsed from #detail_info
  final String category; // Category parsed from HTML (e.g. Twitter, Pixiv)
  final String user; // Artist/User parsed from HTML (e.g. @beni_0214)
  final String? artistUid; // Optional Artist UID for linking to artist profile
  final bool hasArtistPage; // Whether the artist has an artist page (> minArtistCount)
  final List<RelatedWork> relatedWorks;
  String? translatedText;

  ImageDetails({
    required this.id,
    required this.title,
    required this.resolution,
    required this.tags,
    required this.sourceUrl,
    required this.downloadUrl,
    required this.downloadUrls,
    required this.previewUrls,
    required this.starUrls,
    required this.description,
    required this.category,
    required this.user,
    this.artistUid,
    this.hasArtistPage = false,
    this.relatedWorks = const [],
    this.translatedText,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'resolution': resolution,
      'tags': tags,
      'sourceUrl': sourceUrl,
      'downloadUrl': downloadUrl,
      'downloadUrls': downloadUrls,
      'previewUrls': previewUrls,
      'starUrls': starUrls,
      'description': description,
      'category': category,
      'user': user,
      'artistUid': artistUid,
      'hasArtistPage': hasArtistPage,
      'relatedWorks': relatedWorks.map((e) => e.toJson()).toList(),
      'translatedText': translatedText,
    };
  }

  factory ImageDetails.fromJson(Map<String, dynamic> json) {
    return ImageDetails(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      resolution: json['resolution'] ?? '',
      tags: List<String>.from(json['tags'] ?? []),
      sourceUrl: json['sourceUrl'] ?? '',
      downloadUrl: json['downloadUrl'] ?? '',
      downloadUrls: List<String>.from(json['downloadUrls'] ?? []),
      previewUrls: List<String>.from(json['previewUrls'] ?? []),
      starUrls: List<String>.from(json['starUrls'] ?? []),
      description: json['description'] ?? '',
      category: json['category'] ?? 'Other',
      user: json['user'] ?? 'Unknown',
      artistUid: json['artistUid'],
      hasArtistPage: json['hasArtistPage'] ?? false,
      relatedWorks: (json['relatedWorks'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(RelatedWork.fromJson)
              .toList() ??
          const [],
      translatedText: json['translatedText'],
    );
  }
}
