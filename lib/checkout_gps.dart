import 'package:flutter/services.dart';

typedef CheckoutFix = ({double lat, double lng, double accuracy});

class CheckoutGps {
  static const channel = MethodChannel('qamvio/checkout');

  static Future<bool> vpn() async {
    try {
      return await channel.invokeMethod<bool>('vpn') == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> settings(String key) async {
    await channel.invokeMethod<bool>('settings',key);
  }

  static Future<void> cancel() async {
    await channel.invokeMethod<void>('cancel');
  }

  static Future<CheckoutFix> locate() async {
    final raw = await channel.invokeMapMethod<String,dynamic>('fix');
    return validate(raw);
  }

  static CheckoutFix validate(Map<String,dynamic>? raw) {
    final lat = (raw?['lat'] as num?)?.toDouble();
    final lng = (raw?['lng'] as num?)?.toDouble();
    final accuracy = (raw?['accuracy'] as num?)?.toDouble();
    final age = raw?['ageMs'] as int?;
    if (lat == null || !lat.isFinite || lat.abs()>90 ||
        lng == null || !lng.isFinite || lng.abs()>180 ||
        accuracy == null || !accuracy.isFinite || accuracy <= 0 || accuracy>50 ||
        age == null || age<0 || age>15000) {
      throw PlatformException(code:'timeout');
    }
    return (lat:lat,lng:lng,accuracy:accuracy);
  }

  static String message(String code) => switch(code) {
    'permission' => 'د Market په تنظیماتو کې د اپ کارولو پر مهال د دقیق موقعیت اجازه ورکړئ.',
    'disabled' => 'د موبایل موقعیت فعال کړئ، بیا فرمایش تایید کړئ.',
    'mock' => 'موبایل ازمایښتي موقعیت راولېږه. اصلي GPS فعال کړئ او بیا هڅه وکړئ.',
    'cancelled' => 'د موقعیت اخیستل ودرېدل. فرمایش نه دی ثبت شوی.',
    _ => 'دقیق موقعیت ترلاسه نه شو. پرانیستي ځای ته لاړ شئ او بیا هڅه وکړئ.',
  };
}
