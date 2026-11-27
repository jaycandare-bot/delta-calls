import 'package:flutter/material.dart';

import 'theme.dart';
import 'ui/home.dart';

void main() {
  runApp(const DeltaCallsApp());
}

class DeltaCallsApp extends StatelessWidget {
  const DeltaCallsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Delta Calls',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const HomePage(),
    );
  }
}
