/// Who can see an activity or route. Mirrors `public.visibility` in Postgres.
enum ActivityVisibility {
  public,
  followers,
  private;

  static ActivityVisibility fromName(String? value) => switch (value) {
    'public' => ActivityVisibility.public,
    'private' => ActivityVisibility.private,
    _ => ActivityVisibility.followers,
  };

  String get label => switch (this) {
    ActivityVisibility.public => 'Everyone',
    ActivityVisibility.followers => 'Followers',
    ActivityVisibility.private => 'Only me',
  };

  String get description => switch (this) {
    ActivityVisibility.public => 'Any signed-in GOTI user can see it.',
    ActivityVisibility.followers =>
      'Only people you have accepted as followers can see it.',
    ActivityVisibility.private => 'Only you can see it.',
  };
}
