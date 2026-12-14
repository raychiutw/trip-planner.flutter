import 'package:flutter/material.dart';

import '../../ui/tp_tag.dart';

class BotExpiringTag extends StatelessWidget {
  const BotExpiringTag({super.key});

  @override
  Widget build(BuildContext context) =>
      const TpTag(label: '即將到期', emphasized: true);
}
