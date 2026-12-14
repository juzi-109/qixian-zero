enum SearchCategory {
  songs('歌曲'),
  albums('专辑'),
  artists('歌手'),
  playlists('歌单'),
  all('全部');

  const SearchCategory(this.label);
  final String label;
}
