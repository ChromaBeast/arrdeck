import 'package:flutter/foundation.dart';

const _scheme = 'arrdeck';
const _host = 'downloads';

final pendingDownloadLink = ValueNotifier<Uri?>(null);

Uri downloadLink({
  String? serviceId,
  String? queueId,
  String? title,
  String? kind,
  bool fromWidget = false,
}) => Uri(
  scheme: _scheme,
  host: _host,
  queryParameters: {
    if (fromWidget) 'homeWidget': '1',
    if (serviceId != null) 'service': serviceId,
    if (queueId != null) 'item': queueId,
    if (title != null) 'title': title,
    if (kind != null) 'kind': kind,
  },
);

void receiveDownloadLink(Uri? uri) {
  if (uri == null ||
      uri.scheme != _scheme ||
      uri.host != _host ||
      uri.path.isNotEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasFragment) {
    return;
  }
  pendingDownloadLink.value = uri;
}
