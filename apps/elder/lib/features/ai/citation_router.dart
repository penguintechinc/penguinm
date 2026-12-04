import 'package:flutter/material.dart';
import 'package:penguin_ai/penguin_ai.dart';

final RegExp _numericIdPattern = RegExp(r'^\d+$');

/// Quick-prompt presets tailored for Elder on-call triage, vulnerability
/// review, and automation approval inspection inside AI Research.
const List<AiPromptPreset> elderOnCallPresets = <AiPromptPreset>[
  AiPromptPreset(
    label: 'Open critical incidents',
    prompt:
        'List all open critical incidents, their assigned responders, and affected services.',
    icon: Icons.warning_amber_rounded,
  ),
  AiPromptPreset(
    label: 'Who is on call right now?',
    prompt:
        'Who is currently on call across active rotations, including any active overrides?',
    icon: Icons.support_agent,
  ),
  AiPromptPreset(
    label: 'Unremediated critical vulns',
    prompt:
        'Summarize active unremediated critical vulnerabilities and the services or entities they affect.',
    icon: Icons.security,
  ),
  AiPromptPreset(
    label: 'Pending approvals & recent failures',
    prompt:
        'Show pending stream/flow approvals and any recent failed playbook or CodeRun executions.',
    icon: Icons.approval,
  ),
];

/// Maps an Elder [AiCitation] deterministically to a native mobile route path
/// across all 30 known Elder resource types, returning `null` for unknown
/// types so the UI can show an explicit unsupported-citation notice.
String? routeForAiCitation(AiCitation citation) {
  final type = citation.resourceType.trim().toLowerCase();
  final id = citation.id.trim();

  switch (type) {
    case 'issue':
      return _isNumericId(id) ? '/tickets/$id' : '/tickets';
    case 'helpdesk_ticket':
      return _isNumericId(id) ? '/tickets/helpdesk/$id' : '/tickets';
    case 'oncall_rotation':
      return _isNumericId(id) ? '/oncall/rotations/$id' : '/oncall';
    case 'entity':
      return id.isEmpty ? null : '/lookup/entity/${Uri.encodeComponent(id)}';
    case 'service':
      return id.isEmpty ? null : '/lookup/service/${Uri.encodeComponent(id)}';
    case 'vulnerability':
      return id.isEmpty ? null : '/lookup/vuln/${Uri.encodeComponent(id)}';
    case 'document':
      final slugOrId = _extractSlugOrId(citation, '/documents/');
      return slugOrId.isEmpty
          ? null
          : '/lookup/doc/${Uri.encodeComponent(slugOrId)}';
    case 'page':
      final slugOrId = _extractSlugOrId(citation, '/pages/');
      return slugOrId.isEmpty
          ? null
          : '/lookup/page/${Uri.encodeComponent(slugOrId)}';
    case 'diagram':
      return id.isEmpty ? null : '/lookup/diagram/${Uri.encodeComponent(id)}';
    case 'flow':
      return id.isEmpty ? null : '/lookup/flow/${Uri.encodeComponent(id)}';
    case 'stream':
      return id.isEmpty ? null : '/lookup/stream/${Uri.encodeComponent(id)}';
    case 'ai_resource':
      return '/ai?tab=inventory';
    case 'access_review':
    case 'webhook':
      return '/oncall';
    case 'data_store':
    case 'network':
    case 'organization':
    case 'project':
    case 'milestone':
    case 'sbom_component':
    case 'software':
    case 'certificate':
    case 'secret':
    case 'kms_key':
    case 'ipam_prefix':
    case 'ipam_address':
    case 'ipam_vlan':
    case 'discovery_job':
    case 'sync_config':
    case 'identity':
      final trimmedName = citation.name.trim();
      final query = trimmedName.isNotEmpty ? trimmedName : id;
      if (query.isEmpty) {
        return '/lookup';
      }
      return Uri(
        path: '/lookup',
        queryParameters: <String, String>{'q': query},
      ).toString();
    default:
      return null;
  }
}

bool _isNumericId(String id) => _numericIdPattern.hasMatch(id);

String _extractSlugOrId(AiCitation citation, String marker) {
  final rawUrl = citation.url?.trim();
  if (rawUrl != null && rawUrl.isNotEmpty) {
    final uri = Uri.tryParse(rawUrl);
    final path = uri?.path ?? rawUrl.split('?').first.split('#').first;
    final markerIndex = path.indexOf(marker);
    if (markerIndex >= 0) {
      final afterMarker = path.substring(markerIndex + marker.length);
      final rawSegment = afterMarker.split('/').first.trim();
      if (rawSegment.isNotEmpty) {
        try {
          final decoded = Uri.decodeComponent(rawSegment).trim();
          if (decoded.isNotEmpty) {
            return decoded;
          }
        } on ArgumentError {
          return rawSegment;
        }
      }
    }
  }
  return citation.id.trim();
}
