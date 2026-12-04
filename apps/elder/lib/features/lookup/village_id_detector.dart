import '../../core/models/lookup_models.dart';

final RegExp _villageIdPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{16}$',
  caseSensitive: false,
);

/// Returns `true` when [input] (after trimming surrounding whitespace) matches
/// Elder's canonical `xxxxxxxx-xxxxxxxxxxxxxxxx` hexadecimal Village ID format.
bool isVillageId(String input) {
  return _villageIdPattern.hasMatch(input.trim());
}

/// Maps a resolved [VillageIdResolution] to its in-app GoRouter destination, or
/// returns `null` when [res] targets an unsupported type or blank identifier.
String? routeForVillageResolution(VillageIdResolution res) {
  final type = res.resourceType.trim().toLowerCase();
  final rawId = res.resourceId.trim();

  if (type == 'ai_resource') {
    return '/ai?tab=inventory';
  }
  if (rawId.isEmpty) {
    return null;
  }

  final encodedId = Uri.encodeComponent(rawId);
  return switch (type) {
    'issue' || 'incident' => '/tickets/$encodedId',
    'ticket' || 'helpdesk_ticket' => '/tickets/helpdesk/$encodedId',
    'on_call_rotation' ||
    'oncall_rotation' ||
    'rotation' => '/oncall/rotations/$encodedId',
    'entity' => '/lookup/entity/$encodedId',
    'service' => '/lookup/service/$encodedId',
    'vulnerability' || 'vuln' => '/lookup/vuln/$encodedId',
    'document' || 'doc' => '/lookup/doc/$encodedId',
    'page' => '/lookup/page/$encodedId',
    'diagram' => '/lookup/diagram/$encodedId',
    'flow' => '/lookup/flow/$encodedId',
    'playbook' || 'stream' => '/lookup/stream/$encodedId',
    'code_run' ||
    'coderun' ||
    'run' ||
    'run_function' => '/lookup/run/$encodedId',
    'run_execution' || 'code_run_execution' => '/lookup/run-exec/$encodedId',
    _ => null,
  };
}
