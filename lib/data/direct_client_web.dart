import 'package:http/http.dart' as http;

/// The browser keeps its connections by itself.
http.Client directClient() => http.Client();
