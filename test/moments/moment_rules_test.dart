import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/moments/domain/moment_rules.dart';
void main(){
 group('MomentRules',(){
  test('accepts supported photo and video formats',(){expect(MomentRules.validate(extension:'jpg',size:100),isNull);expect(MomentRules.validate(extension:'mp4',size:100),isNull);});
  test('rejects unsupported and oversized media',(){expect(MomentRules.validate(extension:'exe',size:100),isNotNull);expect(MomentRules.validate(extension:'mp4',size:MomentRules.maxBytes+1),isNotNull);});
  test('extracts unique normalized hashtags and mentions',(){expect(MomentRules.hashtags('Hi #Flutter #Connectly #flutter'),['flutter','connectly']);expect(MomentRules.mentions('@Alice and @bob @Alice'),['alice','bob']);});
 });
}
