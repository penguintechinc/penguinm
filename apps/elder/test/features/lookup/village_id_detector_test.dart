import 'package:elder/core/models/lookup_models.dart';
import 'package:elder/features/lookup/village_id_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isVillageId', () {
    test('accepts 8-16 hex IDs case-insensitively with optional padding', () {
      expect(isVillageId('01234567-89abcdef01234567'), isTrue);
      expect(isVillageId('DEADBEEF-0123456789ABCDEF'), isTrue);
      expect(isVillageId('  a1b2c3d4-0123456789abcdef  '), isTrue);
    });

    test('rejects invalid lengths, UUID v4s, legacy prefixes, and blanks', () {
      expect(isVillageId(''), isFalse);
      expect(isVillageId('   '), isFalse);
      expect(isVillageId('vlg-inc101'), isFalse);
      expect(isVillageId('550e8400-e29b-41d4-a716-446655440000'), isFalse);
      expect(isVillageId('0123456-89abcdef01234567'), isFalse);
      expect(isVillageId('01234567-89abcdef0123456'), isFalse);
      expect(isVillageId('01234567-89abcdef012345678'), isFalse);
      expect(isVillageId('0123456z-89abcdef01234567'), isFalse);
    });
  });

  group('routeForVillageResolution', () {
    VillageIdResolution resolution({required String type, String id = '42'}) {
      return VillageIdResolution(
        villageId: 'a1b2c3d4-0123456789abcdef',
        resourceType: type,
        resourceId: id,
        module: type,
      );
    }

    test('maps every supported Elder resource type to its canonical route', () {
      expect(
        routeForVillageResolution(resolution(type: 'issue', id: '101')),
        '/tickets/101',
      );
      expect(
        routeForVillageResolution(resolution(type: 'incident', id: '102')),
        '/tickets/102',
      );
      expect(
        routeForVillageResolution(resolution(type: 'ticket', id: '301')),
        '/tickets/helpdesk/301',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'helpdesk_ticket', id: '302'),
        ),
        '/tickets/helpdesk/302',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'on_call_rotation', id: '11'),
        ),
        '/oncall/rotations/11',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'oncall_rotation', id: '12'),
        ),
        '/oncall/rotations/12',
      );
      expect(
        routeForVillageResolution(resolution(type: 'rotation', id: '13')),
        '/oncall/rotations/13',
      );
      expect(
        routeForVillageResolution(resolution(type: 'entity', id: '401')),
        '/lookup/entity/401',
      );
      expect(
        routeForVillageResolution(resolution(type: 'service', id: '42')),
        '/lookup/service/42',
      );
      expect(
        routeForVillageResolution(resolution(type: 'vulnerability', id: '701')),
        '/lookup/vuln/701',
      );
      expect(
        routeForVillageResolution(resolution(type: 'vuln', id: '702')),
        '/lookup/vuln/702',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'document', id: 'dal2-envoy-runbook'),
        ),
        '/lookup/doc/dal2-envoy-runbook',
      );
      expect(
        routeForVillageResolution(resolution(type: 'doc', id: 'runbook-2')),
        '/lookup/doc/runbook-2',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'page', id: 'dal2-topology-overview'),
        ),
        '/lookup/page/dal2-topology-overview',
      );
      expect(
        routeForVillageResolution(resolution(type: 'diagram', id: '88')),
        '/lookup/diagram/88',
      );
      expect(
        routeForVillageResolution(resolution(type: 'flow', id: '9')),
        '/lookup/flow/9',
      );
      expect(
        routeForVillageResolution(resolution(type: 'playbook', id: '14')),
        '/lookup/stream/14',
      );
      expect(
        routeForVillageResolution(resolution(type: 'stream', id: '15')),
        '/lookup/stream/15',
      );
      expect(
        routeForVillageResolution(resolution(type: 'code_run', id: '5')),
        '/lookup/run/5',
      );
      expect(
        routeForVillageResolution(resolution(type: 'run', id: '6')),
        '/lookup/run/6',
      );
      expect(
        routeForVillageResolution(
          resolution(type: 'run_execution', id: 'run-exec-a1b2c3'),
        ),
        '/lookup/run-exec/run-exec-a1b2c3',
      );
      expect(
        routeForVillageResolution(resolution(type: 'ai_resource', id: '1')),
        '/ai?tab=inventory',
      );
    });

    test(
      'normalizes casing, URL-encodes slugs, and fails null on unknown/blank',
      () {
        expect(
          routeForVillageResolution(
            resolution(type: '  DOCUMENT ', id: 'my runbook/v1'),
          ),
          '/lookup/doc/my%20runbook%2Fv1',
        );
        expect(
          routeForVillageResolution(resolution(type: 'entity', id: '   ')),
          isNull,
        );
        expect(
          routeForVillageResolution(resolution(type: 'unknown_type', id: '10')),
          isNull,
        );
      },
    );
  });
}
