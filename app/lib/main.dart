import 'package:material_ui/material_ui.dart';

import 'home.dart';
import 'pairing.dart';
import 'phone.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AppDrop(phone: Phone()..refresh()));
}

class AppDrop extends StatelessWidget {
  const AppDrop({super.key, required this.phone});
  final Phone phone;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AppDrop',
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    home: ListenableBuilder(
      listenable: phone,
      builder: (context, _) {
        final state = phone.state;
        if (state == null) return const Scaffold();
        if (phone.pairLink != null) return ConfirmPage(phone: phone);
        if (!state.paired) return ConnectPage(phone: phone);
        return HomePage(phone: phone);
      },
    ),
  );
}
