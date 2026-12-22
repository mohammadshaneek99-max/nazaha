import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

/// Asks the proctor to compare the student's face with the ID card.
///
/// This is the only step that stops somebody sitting the exam for a willing friend: an account,
/// a phone and even its fingerprint can all be lent, a face cannot.
class IdentityGate extends StatelessWidget {
  final bool newPhone;
  final bool busy;
  final VoidCallback onMatch;
  final VoidCallback onMismatch;

  const IdentityGate({
    super.key,
    required this.newPhone,
    required this.busy,
    required this.onMatch,
    required this.onMismatch,
  });

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (newPhone) ...[const NewPhoneNotice(), const SizedBox(height: 12)],
      const Text(
        'اطلب هويته وقارن الصورة والاسم معه',
        textAlign: TextAlign.center,
        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
      const SizedBox(height: 12),
      PrimaryButton('الوجه مطابق للهوية', icon: Icons.how_to_reg_rounded, busy: busy, onPressed: onMatch),
      const SizedBox(height: 8),
      TextButton(
        onPressed: busy ? null : onMismatch,
        child: const Text('مش نفس الشخص', style: TextStyle(color: Nz.red, fontWeight: FontWeight.w600)),
      ),
    ]);
  }
}

class NewPhoneNotice extends StatelessWidget {
  const NewPhoneNotice({super.key});

  @override
  Widget build(BuildContext context) => const NzCard(
        borderColor: Nz.amber,
        child: Row(children: [
          Icon(Icons.phonelink_setup_rounded, color: Nz.amber),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'جوال جديد: دخل على حسابه من جديد قبل أقل من 3 أيام. دقّق بالهوية أكثر.',
              style: TextStyle(fontSize: 13.5, height: 1.45),
            ),
          ),
        ]),
      );
}
