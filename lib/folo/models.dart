// Folo 官方 API 返回结构对应的数据模型。
// 字段名与 api.folo.is 的响应保持一致，避免二次映射。

class FoloUser {
  final String id;
  final String name;
  final String email;
  final String image;

  const FoloUser({required this.id, required this.name, required this.email, required this.image});

  factory FoloUser.fromJson(Map<String, dynamic> json) {
    return FoloUser(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      email: '${json['email'] ?? ''}',
      image: '${json['image'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email, 'image': image};
}

class FoloFeed {
  final String id;
  final String title;
  final String url;
  final String siteUrl;
  final String image;
  final String description;
  final String errorMessage;

  const FoloFeed({
    required this.id,
    required this.title,
    required this.url,
    required this.siteUrl,
    required this.image,
    required this.description,
    required this.errorMessage,
  });

  factory FoloFeed.fromJson(Map<String, dynamic> json) {
    return FoloFeed(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      url: '${json['url'] ?? ''}',
      siteUrl: '${json['siteUrl'] ?? ''}',
      image: '${json['image'] ?? ''}',
      description: '${json['description'] ?? ''}',
      errorMessage: '${json['errorMessage'] ?? ''}',
    );
  }
}

class FoloSubscription {
  final String feedId;
  final String title;
  final String category;
  final int view;
  final FoloFeed feed;

  /// 未读数、条目总数与星标数都按本地条目统计，只用于列表角标
  int unread;
  int total;
  int starred;

  FoloSubscription({
    required this.feedId,
    required this.title,
    required this.category,
    required this.view,
    required this.feed,
    this.unread = 0,
    this.total = 0,
    this.starred = 0,
  });

  factory FoloSubscription.fromJson(Map<String, dynamic> json) {
    final feedJson = json['feeds'];
    return FoloSubscription(
      feedId: '${json['feedId'] ?? ''}',
      title: '${json['title'] ?? ''}',
      category: '${json['category'] ?? ''}',
      view: json['view'] is int ? json['view'] as int : 0,
      feed: feedJson is Map<String, dynamic>
          ? FoloFeed.fromJson(feedJson)
          : const FoloFeed(id: '', title: '', url: '', siteUrl: '', image: '', description: '', errorMessage: ''),
    );
  }

  String get displayTitle => title.isNotEmpty ? title : (feed.title.isNotEmpty ? feed.title : feed.url);
}

class FoloMedia {
  final String url;
  final String type;

  const FoloMedia({required this.url, required this.type});

  factory FoloMedia.fromJson(Map<String, dynamic> json) {
    return FoloMedia(url: '${json['url'] ?? ''}', type: '${json['type'] ?? ''}');
  }
}

class FoloEntry {
  final String id;
  final String title;
  final String url;
  final String description;
  final String content;
  final String author;
  final String authorAvatar;
  final DateTime publishedAt;
  final List<FoloMedia> media;
  final FoloFeed feed;
  final int view;

  bool read;
  bool starred;

  FoloEntry({
    required this.id,
    required this.title,
    required this.url,
    required this.description,
    required this.content,
    required this.author,
    required this.authorAvatar,
    required this.publishedAt,
    required this.media,
    required this.feed,
    required this.view,
    required this.read,
    required this.starred,
  });

  factory FoloEntry.fromJson(Map<String, dynamic> json) {
    final entryJson = (json['entries'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final feedJson = json['feeds'];
    final mediaJson = entryJson['media'];

    return FoloEntry(
      id: '${entryJson['id'] ?? ''}',
      title: '${entryJson['title'] ?? ''}',
      url: '${entryJson['url'] ?? ''}',
      description: '${entryJson['description'] ?? ''}',
      content: '${entryJson['content'] ?? ''}',
      author: '${entryJson['author'] ?? ''}',
      authorAvatar: '${entryJson['authorAvatar'] ?? ''}',
      publishedAt: DateTime.tryParse('${entryJson['publishedAt'] ?? ''}')?.toLocal() ?? DateTime.now(),
      media: mediaJson is List
          ? mediaJson.whereType<Map<String, dynamic>>().map(FoloMedia.fromJson).toList()
          : const <FoloMedia>[],
      feed: feedJson is Map<String, dynamic>
          ? FoloFeed.fromJson(feedJson)
          : const FoloFeed(id: '', title: '', url: '', siteUrl: '', image: '', description: '', errorMessage: ''),
      view: json['view'] is int ? json['view'] as int : 0,
      read: json['read'] == true,
      // 接口只在条目被收藏时返回 collections 字段
      starred: json['collections'] != null,
    );
  }

  /// 列表缩略图：优先取第一张 photo 类型的媒体
  String get thumbnail {
    for (final item in media) {
      if (item.type == 'photo' && item.url.isNotEmpty) return item.url;
    }
    return '';
  }

  /// 正文优先用 content，退化到 description
  String get body => content.trim().isNotEmpty ? content : description;

  String get summary {
    final plain = description.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (plain.isNotEmpty) return plain;
    final fallback = content.replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (fallback.isEmpty) return '无内容摘要';
    return fallback.length > 90 ? '${fallback.substring(0, 90)}...' : fallback;
  }
}
