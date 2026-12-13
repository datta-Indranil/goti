import 'package:flutter_test/flutter_test.dart';
import 'package:goti/features/profile/domain/profile.dart';

void main() {
  test('parses a profiles row', () {
    final p = Profile.fromJson({
      'id': 'u1',
      'username': 'nadia_rides',
      'display_name': 'Nadia Islam',
      'bio': null,
      'city': 'Dhaka',
      'avatar_path': 'u1/avatar-1.jpg',
    });
    expect(p.displayName, 'Nadia Islam');
    expect(p.avatarPath, 'u1/avatar-1.jpg');
    expect(p.city, 'Dhaka');
  });

  test('initials', () {
    expect(const Profile(id: '1', displayName: 'Nadia Islam').initials, 'NI');
    expect(const Profile(id: '1', displayName: 'nadia').initials, 'N');
    expect(const Profile(id: '1', username: 'rider').initials, 'R');
    expect(const Profile(id: '1').initials, '?');
  });

  test('changes trim text, lowercase usernames and blank out empty fields', () {
    const changes = ProfileChanges(
      displayName: '  Nadia  ',
      username: 'Nadia_Rides',
      bio: '   ',
      city: ' Dhaka ',
    );
    expect(changes.toJson(), {
      'display_name': 'Nadia',
      'username': 'nadia_rides',
      'bio': null,
      'city': 'Dhaka',
    });
  });
}
