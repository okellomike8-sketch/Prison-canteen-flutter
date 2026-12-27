import 'package:flutter/material.dart';

class BackNavHelper {
static void goBack(BuildContext context, {String fallbackRoute = '/'}) {
if (Navigator.of(context).canPop()) {
  Navigator.of(context).pop();
} else {
  Navigator.of(context).pushNamedAndRemoveUntil(fallbackRoute, (route) => false);
}
}

static Widget leadingIconButton(
BuildContext context, {
String fallbackRoute = '/',
Color? color,
}) {
return IconButton(
  icon: Icon(Icons.arrow_back, color: color),
  tooltip: 'Back',
  onPressed: () => goBack(context, fallbackRoute: fallbackRoute),
);
}
}