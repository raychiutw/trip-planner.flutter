import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 判斷「離開前景多久」與行程倒數用的時鐘；測試可注入。
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
