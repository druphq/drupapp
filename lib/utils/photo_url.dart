/// The picture link inside whatever the server sent for a photo: either a
/// plain link or an object like `{url, publicId}`. Empty when there is none.
String photoUrlOf(Object? photo) {
  if (photo is Map) return photoUrlOf(photo['url']);
  final text = photo?.toString().trim() ?? '';
  return text.startsWith('http') ? text : '';
}
