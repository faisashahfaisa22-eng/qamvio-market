import 'package:flutter/material.dart';

typedef DeliveryEntry = (String, int);

class DeliveryDialog extends StatefulWidget {
  const DeliveryDialog({super.key, required this.order, required this.expected});
  final String order;
  final int expected;

  @override
  State<DeliveryDialog> createState() => _DeliveryDialogState();
}

class _DeliveryDialogState extends State<DeliveryDialog> {
  final form = GlobalKey<FormState>();
  String otp = '';
  String cash = '';
  bool closing = false;

  String normalize(String input) {
    const digits = '۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩';
    return input.trim().replaceAllMapped(RegExp('[۰-۹٠-٩]'),
        (m) => (digits.indexOf(m[0]!) % 10).toString());
  }

  void close([DeliveryEntry? value]) {
    if (closing || ModalRoute.of(context)?.isCurrent != true) return;
    closing = true;
    Navigator.of(context).pop(value);
  }

  void confirm() {
    if (closing || !form.currentState!.validate()) return;
    close((otp, int.parse(cash)));
  }

  @override
  Widget build(BuildContext context) {
    // TextFormField owns its controller until the route finishes animating.
    return AlertDialog(
      scrollable: true,
      title: Text(widget.order),
      content: Form(
        key: form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'د مشتري شپږ عددي OTP'),
            onChanged: (v) => otp = normalize(v),
            validator: (_) => RegExp(r'^[0-9]{6}$').hasMatch(otp)
                ? null : 'شپږ عددي کوډ ولیکه',
          ),
          const SizedBox(height: 16),
          TextFormField(
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: 'ترلاسه شوې افغانۍ',
              helperText: 'د فرمایش بیه: ${widget.expected} افغانۍ',
            ),
            onChanged: (v) => cash = normalize(v),
            validator: (_) => RegExp(r'^[0-9]+$').hasMatch(cash) &&
                    int.tryParse(cash) == widget.expected
                ? null : 'ترلاسه شوې پیسې له بیې سره سمون نه لري',
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => close(), child: const Text('بېرته')),
        FilledButton(onPressed: confirm, child: const Text('پیسې او سپارل تایید کړه')),
      ],
    );
  }
}
