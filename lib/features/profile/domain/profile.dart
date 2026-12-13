import 'package:freezed_annotation/freezed_annotation.dart';

part 'profile.freezed.dart';
part 'profile.g.dart';

/// A row of `public.profiles`.
@freezed
abstract class Profile with _$Profile {
  const factory Profile({
    required String id,
    String? username,
    @Default('') String displayName,
    String? bio,
    String? city,
    String? avatarPath,
  }) = _Profile;

  const Profile._();

  factory Profile.fromJson(Map<String, dynamic> json) =>
      _$ProfileFromJson(json);

  /// Up to two initials for the avatar fallback.
  String get initials {
    final source = displayName.trim().isNotEmpty
        ? displayName.trim()
        : (username ?? '').trim();
    if (source.isEmpty) return '?';
    final words = source.split(RegExp(r'\s+'));
    final letters = words.length == 1
        ? words.first.substring(0, 1)
        : '${words.first.substring(0, 1)}${words.last.substring(0, 1)}';
    return letters.toUpperCase();
  }
}

/// Editable profile fields.
class ProfileChanges {
  const ProfileChanges({
    required this.displayName,
    this.username,
    this.bio,
    this.city,
  });

  final String displayName;
  final String? username;
  final String? bio;
  final String? city;

  static String? _blankToNull(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v.trim();

  Map<String, Object?> toJson() => {
    'display_name': displayName.trim(),
    'username': _blankToNull(username)?.toLowerCase(),
    'bio': _blankToNull(bio),
    'city': _blankToNull(city),
  };
}
