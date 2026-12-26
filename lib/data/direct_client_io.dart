import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Keeps the connection between two bills: the next save needn't greet the
/// server first.
http.Client directClient() => IOClient(HttpClient()
  ..idleTimeout = const Duration(minutes: 3)
  ..connectionTimeout = const Duration(seconds: 8));
