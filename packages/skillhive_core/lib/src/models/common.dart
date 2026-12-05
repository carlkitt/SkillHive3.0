import 'json.dart';

/// A page of a list (`{ items, page, hasMore }`).
class PageOf<T> {
  const PageOf({required this.items, required this.page, required this.hasMore, this.total});

  final List<T> items;
  final int page;
  final bool hasMore;

  /// Only some lists send a total.
  final int? total;

  factory PageOf.fromJson(Json json, T Function(Json) item) => PageOf(
    items: [for (final e in json.objs('items')) item(e)],
    page: json.integer('page', 1),
    hasMore: json.flag('hasMore'),
    total: json.optInt('total'),
  );

  static PageOf<T> empty<T>() => PageOf<T>(items: const [], page: 1, hasMore: false);
}

/// What anyone may see about a person.
class PublicUser {
  const PublicUser({
    required this.id,
    required this.username,
    required this.fullName,
    required this.initials,
    this.avatarUrl,
    this.roles = const [],
    this.level = 1,
    this.college,
    this.course,
    this.yearLevel,
    this.bio,
  });

  final String id;
  final String username;
  final String fullName;
  final String initials;
  final String? avatarUrl;
  final List<String> roles;
  final int level;
  final String? college;
  final String? course;
  final int? yearLevel;
  final String? bio;

  bool get isTutor => roles.contains('tutor');
  bool get isAdmin => roles.contains('admin');

  factory PublicUser.fromJson(Json j) => PublicUser(
    id: j.str('id'),
    username: j.str('username'),
    fullName: j.str('fullName', 'Unknown'),
    initials: j.str('initials', '?'),
    avatarUrl: j.optStr('avatarUrl'),
    roles: j.strs('roles'),
    level: j.integer('level', 1),
    college: j.optStr('college'),
    course: j.optStr('course'),
    yearLevel: j.optInt('yearLevel'),
    bio: j.optStr('bio'),
  );

  static PublicUser? maybe(Json? j) => j == null ? null : PublicUser.fromJson(j);
}

/// One item in the notification bell.
class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.data,
    required this.read,
    required this.createdAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Json data;
  final bool read;
  final DateTime? createdAt;

  factory NotificationItem.fromJson(Json j) => NotificationItem(
    id: j.str('id'),
    type: j.str('type'),
    title: j.str('title'),
    body: j.str('body'),
    data: j.obj('data'),
    read: j.flag('read'),
    createdAt: j.date('createdAt'),
  );
}

/// A chat message (direct and support chats).
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.fromSupport,
    required this.kind,
    required this.body,
    required this.clientId,
    required this.readBy,
    required this.createdAt,
    this.sessionRequest,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final bool fromSupport;
  final String kind;
  final String body;
  final String clientId;
  final List<String> readBy;
  final DateTime? createdAt;
  final Json? sessionRequest;

  factory ChatMessage.fromJson(Json j) => ChatMessage(
    id: j.str('id'),
    conversationId: j.str('conversationId'),
    senderId: j.str('senderId'),
    fromSupport: j.flag('fromSupport'),
    kind: j.str('kind', 'text'),
    body: j.str('body'),
    clientId: j.str('clientId'),
    readBy: j.strs('readBy'),
    createdAt: j.date('createdAt'),
    sessionRequest: j.optObj('sessionRequest'),
  );
}
