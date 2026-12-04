import 'package:flutter/foundation.dart';
import 'package:penguin_diagram_viewer/penguin_diagram_viewer.dart';

import 'issue_models.dart';
import 'json_parsers.dart';

/// Parses flexible entity/service tags that Elder may emit either as a JSON
/// `List<String>` (user classification tags) or a JSON `Map<String, dynamic>`
/// (Kubernetes labels / cloud provider key-value tags).
List<String> _parseFlexibleTags(Object? raw, String field) {
  if (raw == null) {
    return const <String>[];
  }
  if (raw is List<Object?>) {
    return JsonParsers.stringList(raw, field);
  }
  if (raw is Map<Object?, Object?>) {
    final map = JsonParsers.requireMap(raw, field);
    final entries = <String>[
      for (final entry in map.entries) '${entry.key}=${entry.value ?? ''}',
    ];
    return List<String>.unmodifiable(entries);
  }
  throw FormatException('Expected "$field" to be a List or Map');
}

/// Parses optional label key-value pairs from a tag map when Elder emits
/// K8s/cloud labels instead of a plain tag array.
Map<String, String> _parseTagLabels(Object? raw, String field) {
  if (raw is! Map<Object?, Object?>) {
    return const <String, String>{};
  }
  final map = JsonParsers.requireMap(raw, field);
  final labels = <String, String>{};
  for (final entry in map.entries) {
    final value = entry.value;
    if (value == null) {
      continue;
    }
    labels[entry.key] = value.toString();
  }
  return Map<String, String>.unmodifiable(labels);
}

/// Parses SBOM package or version entries that may arrive as plain strings or
/// structured `{name, version}` maps.
List<String> _parseFlexiblePackageList(Object? raw, String field) {
  if (raw == null) {
    return const <String>[];
  }
  final list = JsonParsers.requireList(raw, field);
  final items = <String>[];
  for (var i = 0; i < list.length; i++) {
    final element = list[i];
    if (element is String) {
      items.add(element);
    } else if (element is Map<Object?, Object?>) {
      final map = JsonParsers.requireMap(element, '$field[$i]');
      final name = JsonParsers.optionalString(map, 'name', altKey: 'package');
      final version = JsonParsers.optionalString(map, 'version');
      if (name != null && version != null && version.isNotEmpty) {
        items.add('$name@$version');
      } else if (name != null) {
        items.add(name);
      } else {
        throw FormatException('Missing package name at $field[$i]');
      }
    } else {
      throw FormatException('Expected String or Map at $field[$i]');
    }
  }
  return List<String>.unmodifiable(items);
}

/// Infrastructure or organizational entity from `/api/v1/entities` or search.
@immutable
class ElderEntity {
  /// Creates an [ElderEntity] instance.
  const ElderEntity({
    required this.id,
    this.villageId,
    this.organizationId,
    this.parentId,
    required this.name,
    required this.entityType,
    this.subType,
    this.externalId,
    this.cloudProvider,
    this.region,
    this.status,
    this.isManaged = false,
    this.tags = const <String>[],
    this.tagLabels = const <String, String>{},
    this.metadata,
    this.lastSeenAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderEntity] from `/api/v1/entities` or `/api/v1/search`.
  factory ElderEntity.fromJson(Map<String, Object?> json) {
    final rawTags = json['tags'];
    return ElderEntity(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      organizationId: JsonParsers.optionalInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      parentId: JsonParsers.optionalInt(json, 'parent_id', altKey: 'parentId'),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      entityType: JsonParsers.requireLowerEnum(
        json,
        'entity_type',
        altKey: 'type',
      ),
      subType: JsonParsers.optionalString(json, 'sub_type', altKey: 'subType'),
      externalId: JsonParsers.optionalString(
        json,
        'external_id',
        altKey: 'externalId',
      ),
      cloudProvider: JsonParsers.optionalString(
        json,
        'cloud_provider',
        altKey: 'cloudProvider',
      ),
      region: JsonParsers.optionalString(json, 'region'),
      status: JsonParsers.optionalString(json, 'status')?.trim().toLowerCase(),
      isManaged: JsonParsers.flexibleBool(
        json,
        'is_managed',
        altKey: 'isManaged',
        defaultValue: false,
      ),
      tags: _parseFlexibleTags(rawTags, 'tags'),
      tagLabels: _parseTagLabels(rawTags, 'tags'),
      metadata: JsonParsers.optionalMap(
        JsonParsers.lookup(json, 'metadata', altKey: 'entity_metadata'),
        'metadata',
      ),
      lastSeenAt: JsonParsers.optionalDateTime(
        json,
        'last_seen_at',
        altKey: 'lastSeenAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric entity identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Owning organization identifier.
  final int? organizationId;

  /// Optional parent entity identifier in the infrastructure hierarchy.
  final int? parentId;

  /// Human-readable entity name.
  final String name;

  /// Normalized lowercase entity type (for example `compute` or `network`).
  final String entityType;

  /// Optional entity subtype (for example `k8s_node` or `k8s_deployment`).
  final String? subType;

  /// Cloud or external system identifier.
  final String? externalId;

  /// Hosting cloud provider name.
  final String? cloudProvider;

  /// Cloud region or physical location string.
  final String? region;

  /// Normalized lowercase lifecycle status if present.
  final String? status;

  /// Whether this entity is actively managed by Elder.
  final bool isManaged;

  /// Normalized list of classification tags or `key=value` label entries.
  final List<String> tags;

  /// Label dictionary preserved when backend emits map-shaped K8s tags.
  final Map<String, String> tagLabels;

  /// Optional unstructured entity metadata map.
  final Map<String, Object?>? metadata;

  /// Last discovery check-in timestamp.
  final DateTime? lastSeenAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Organization unit returned inside `/api/v1/search` results.
@immutable
class ElderOrganization {
  /// Creates an [ElderOrganization] instance.
  const ElderOrganization({
    required this.id,
    this.villageId,
    this.tenantId,
    this.parentId,
    required this.name,
    this.slug,
    this.displayName,
    this.description,
    this.organizationType,
    this.cloudProvider,
    this.region,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderOrganization] from an Elder organization JSON map.
  factory ElderOrganization.fromJson(Map<String, Object?> json) {
    return ElderOrganization(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      parentId: JsonParsers.optionalInt(json, 'parent_id', altKey: 'parentId'),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      slug: JsonParsers.optionalString(json, 'slug'),
      displayName: JsonParsers.optionalString(
        json,
        'display_name',
        altKey: 'displayName',
      ),
      description: JsonParsers.optionalString(json, 'description'),
      organizationType: JsonParsers.optionalString(
        json,
        'organization_type',
        altKey: 'type',
      )?.trim().toLowerCase(),
      cloudProvider: JsonParsers.optionalString(
        json,
        'cloud_provider',
        altKey: 'cloudProvider',
      ),
      region: JsonParsers.optionalString(json, 'region'),
      isActive: JsonParsers.flexibleBool(
        json,
        'is_active',
        altKey: 'isActive',
        defaultValue: true,
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric organization identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Owning tenant identifier.
  final int? tenantId;

  /// Parent organization identifier if nested.
  final int? parentId;

  /// Organization name.
  final String name;

  /// Optional URL-friendly slug.
  final String? slug;

  /// Optional display title.
  final String? displayName;

  /// Optional organization description.
  final String? description;

  /// Normalized organization type (such as `organization`, `team`, or `department`).
  final String? organizationType;

  /// Cloud provider associated with this organization.
  final String? cloudProvider;

  /// Cloud region associated with this organization.
  final String? region;

  /// Whether the organization is currently active.
  final bool isActive;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Software or runtime service entry returned by `/api/v1/services`.
@immutable
class ElderService {
  /// Creates an [ElderService] instance.
  const ElderService({
    required this.id,
    this.villageId,
    this.tenantId,
    this.organizationId,
    this.identityId,
    required this.name,
    this.serviceType,
    this.subType,
    this.externalId,
    this.namespace,
    this.cluster,
    this.endpoint,
    this.port,
    this.protocol,
    this.status,
    this.tags = const <String>[],
    this.metadata,
    this.lastSeenAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderService] from an Elder `/api/v1/services` JSON map.
  factory ElderService.fromJson(Map<String, Object?> json) {
    return ElderService(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      organizationId: JsonParsers.optionalInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      identityId: JsonParsers.optionalInt(
        json,
        'identity_id',
        altKey: 'identityId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      serviceType: JsonParsers.optionalString(
        json,
        'type',
        altKey: 'service_type',
      )?.trim().toLowerCase(),
      subType: JsonParsers.optionalString(json, 'sub_type', altKey: 'subType'),
      externalId: JsonParsers.optionalString(
        json,
        'external_id',
        altKey: 'externalId',
      ),
      namespace: JsonParsers.optionalString(json, 'namespace'),
      cluster: JsonParsers.optionalString(json, 'cluster'),
      endpoint: JsonParsers.optionalString(json, 'endpoint'),
      port: JsonParsers.optionalInt(json, 'port'),
      protocol: JsonParsers.optionalString(json, 'protocol'),
      status: JsonParsers.optionalString(json, 'status')?.trim().toLowerCase(),
      tags: _parseFlexibleTags(json['tags'], 'tags'),
      metadata: JsonParsers.optionalMap(json['metadata'], 'metadata'),
      lastSeenAt: JsonParsers.optionalDateTime(
        json,
        'last_seen_at',
        altKey: 'lastSeenAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric service identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Owning tenant identifier.
  final int? tenantId;

  /// Owning organization identifier.
  final int? organizationId;

  /// Owning identity identifier when present.
  final int? identityId;

  /// Service name.
  final String name;

  /// Normalized service classification type.
  final String? serviceType;

  /// Optional service subtype.
  final String? subType;

  /// External identifier in a registry or orchestrator.
  final String? externalId;

  /// Kubernetes or runtime namespace.
  final String? namespace;

  /// Hosting cluster name.
  final String? cluster;

  /// Service endpoint host or URL.
  final String? endpoint;

  /// Serving port number if exposed.
  final int? port;

  /// Transport or application protocol.
  final String? protocol;

  /// Normalized lowercase lifecycle status (`active`, `deprecated`, etc.).
  final String? status;

  /// Service classification tags.
  final List<String> tags;

  /// Optional service metadata map.
  final Map<String, Object?>? metadata;

  /// Last discovery timestamp.
  final DateTime? lastSeenAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Compact remediation issue summary attached to an [ElderVulnerability].
@immutable
class VulnerabilityIssueSummary {
  /// Creates a [VulnerabilityIssueSummary] instance.
  const VulnerabilityIssueSummary({
    required this.id,
    required this.title,
    required this.status,
    required this.priority,
    this.villageId,
  });

  /// Parses a [VulnerabilityIssueSummary] from an Elder `remediation_issue` map.
  factory VulnerabilityIssueSummary.fromJson(Map<String, Object?> json) {
    return VulnerabilityIssueSummary(
      id: JsonParsers.requireInt(json, 'id'),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      priority: JsonParsers.requireLowerEnum(json, 'priority'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
    );
  }

  /// Numeric remediation issue ID.
  final int id;

  /// Issue title.
  final String title;

  /// Normalized lowercase issue status.
  final String status;

  /// Normalized lowercase issue priority.
  final String priority;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;
}

/// Affected service or software component entry on an [ElderVulnerability].
@immutable
class VulnerabilityAffectedEntity {
  /// Creates a [VulnerabilityAffectedEntity] instance.
  const VulnerabilityAffectedEntity({
    required this.parentType,
    required this.parentName,
    this.sourceFile,
  });

  /// Parses a [VulnerabilityAffectedEntity] from an `affected_entities` element.
  factory VulnerabilityAffectedEntity.fromJson(Map<String, Object?> json) {
    return VulnerabilityAffectedEntity(
      parentType: JsonParsers.requireLowerEnum(
        json,
        'parent_type',
        altKey: 'parentType',
      ),
      parentName: JsonParsers.requireNonEmptyString(
        json,
        'parent_name',
        altKey: 'parentName',
      ),
      sourceFile: JsonParsers.optionalString(
        json,
        'source_file',
        altKey: 'sourceFile',
      ),
    );
  }

  /// Normalized parent resource type (`service`, `software`, etc.).
  final String parentType;

  /// Display name of the affected service or software asset.
  final String parentName;

  /// Optional SBOM manifest file path where the dependency was detected.
  final String? sourceFile;
}

/// Security vulnerability record from `/api/v1/vulnerabilities`.
@immutable
class ElderVulnerability {
  /// Creates an [ElderVulnerability] instance.
  const ElderVulnerability({
    required this.id,
    this.tenantId,
    this.villageId,
    required this.cveId,
    required this.severity,
    this.cvssScore,
    this.cvssVector,
    this.title,
    this.description,
    this.affectedPackages = const <String>[],
    this.fixedVersions = const <String>[],
    this.aliases = const <String>[],
    this.references = const <String>[],
    this.source,
    this.isActive = true,
    this.ownerOrganizationId,
    this.ownerOrganizationName,
    this.ownerEntityId,
    this.ownerEntityName,
    this.adjustedRiskScore,
    this.remediationIssueId,
    this.remediationIssue,
    this.affectedEntities,
    this.publishedAt,
    this.modifiedAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderVulnerability] from `/api/v1/vulnerabilities`.
  factory ElderVulnerability.fromJson(Map<String, Object?> json) {
    final rawRemediationIssue = JsonParsers.optionalMap(
      JsonParsers.lookup(json, 'remediation_issue', altKey: 'remediationIssue'),
      'remediation_issue',
    );
    final rawAffectedEntities = JsonParsers.optionalList(
      JsonParsers.lookup(json, 'affected_entities', altKey: 'affectedEntities'),
      'affected_entities',
    );

    return ElderVulnerability(
      id: JsonParsers.requireInt(json, 'id'),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      cveId: JsonParsers.requireNonEmptyString(json, 'cve_id', altKey: 'cveId'),
      severity: JsonParsers.requireLowerEnum(json, 'severity'),
      cvssScore: JsonParsers.optionalDouble(
        json,
        'cvss_score',
        altKey: 'cvssScore',
      ),
      cvssVector: JsonParsers.optionalString(
        json,
        'cvss_vector',
        altKey: 'cvssVector',
      ),
      title: JsonParsers.optionalString(json, 'title'),
      description: JsonParsers.optionalString(json, 'description'),
      affectedPackages: _parseFlexiblePackageList(
        JsonParsers.lookup(
          json,
          'affected_packages',
          altKey: 'affectedPackages',
        ),
        'affected_packages',
      ),
      fixedVersions: _parseFlexiblePackageList(
        JsonParsers.lookup(json, 'fixed_versions', altKey: 'fixedVersions'),
        'fixed_versions',
      ),
      aliases: JsonParsers.stringList(json['aliases'], 'aliases'),
      references: JsonParsers.stringList(json['references'], 'references'),
      source: JsonParsers.optionalString(json, 'source'),
      isActive: JsonParsers.flexibleBool(
        json,
        'is_active',
        altKey: 'isActive',
        defaultValue: true,
      ),
      ownerOrganizationId: JsonParsers.optionalInt(
        json,
        'owner_organization_id',
        altKey: 'ownerOrganizationId',
      ),
      ownerOrganizationName: JsonParsers.optionalString(
        json,
        'owner_organization_name',
        altKey: 'ownerOrganizationName',
      ),
      ownerEntityId: JsonParsers.optionalInt(
        json,
        'owner_entity_id',
        altKey: 'ownerEntityId',
      ),
      ownerEntityName: JsonParsers.optionalString(
        json,
        'owner_entity_name',
        altKey: 'ownerEntityName',
      ),
      adjustedRiskScore: JsonParsers.optionalString(
        json,
        'adjusted_risk_score',
        altKey: 'adjustedRiskScore',
      ),
      remediationIssueId: JsonParsers.optionalInt(
        json,
        'remediation_issue_id',
        altKey: 'remediationIssueId',
      ),
      remediationIssue: rawRemediationIssue == null
          ? null
          : VulnerabilityIssueSummary.fromJson(rawRemediationIssue),
      affectedEntities: rawAffectedEntities == null
          ? null
          : JsonParsers.objectList<VulnerabilityAffectedEntity>(
              rawAffectedEntities,
              'affected_entities',
              VulnerabilityAffectedEntity.fromJson,
            ),
      publishedAt: JsonParsers.optionalDateTime(
        json,
        'published_at',
        altKey: 'publishedAt',
      ),
      modifiedAt: JsonParsers.optionalDateTime(
        json,
        'modified_at',
        altKey: 'modifiedAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric vulnerability identifier.
  final int id;

  /// Owning tenant identifier.
  final int? tenantId;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// CVE or advisory identifier (for example `CVE-2026-4123`).
  final String cveId;

  /// Normalized lowercase severity (`critical`, `high`, `medium`, `low`).
  final String severity;

  /// Optional CVSS base score (`0.0` to `10.0`).
  final double? cvssScore;

  /// Optional CVSS vector string.
  final String? cvssVector;

  /// Short vulnerability summary title.
  final String? title;

  /// Full vulnerability description.
  final String? description;

  /// Affected package names/versions.
  final List<String> affectedPackages;

  /// Patched versions resolving the vulnerability.
  final List<String> fixedVersions;

  /// Advisory alias identifiers (such as GHSA IDs).
  final List<String> aliases;

  /// Advisory reference URLs.
  final List<String> references;

  /// Advisory feed source (`nvd`, `osv`, `manual`, etc.).
  final String? source;

  /// Whether this vulnerability record is active.
  final bool isActive;

  /// Optional owning organization ID.
  final int? ownerOrganizationId;

  /// Enriched display name of the owning organization.
  final String? ownerOrganizationName;

  /// Optional owning entity ID.
  final int? ownerEntityId;

  /// Enriched display name of the owning entity.
  final String? ownerEntityName;

  /// Optional overridden organizational risk score label.
  final String? adjustedRiskScore;

  /// Linked remediation issue ID if already triaged.
  final int? remediationIssueId;

  /// Embedded summary of the linked remediation issue when present.
  final VulnerabilityIssueSummary? remediationIssue;

  /// Affected component parents when included on list responses (`null` on detail).
  final List<VulnerabilityAffectedEntity>? affectedEntities;

  /// Advisory publication timestamp.
  final DateTime? publishedAt;

  /// Upstream advisory modification timestamp.
  final DateTime? modifiedAt;

  /// Record creation timestamp.
  final DateTime? createdAt;

  /// Record update timestamp.
  final DateTime? updatedAt;
}

/// Combined response from `POST /api/v1/vulnerabilities/{id}/create-issue`.
@immutable
class VulnerabilityIssueLinkResult {
  /// Creates a [VulnerabilityIssueLinkResult] instance.
  const VulnerabilityIssueLinkResult({
    required this.issue,
    required this.vulnerability,
  });

  /// Parses the created remediation issue summary and updated vulnerability.
  factory VulnerabilityIssueLinkResult.fromJson(Map<String, Object?> json) {
    final issueMap = JsonParsers.requireMap(json['issue'], 'issue');
    final vulnMap = JsonParsers.requireMap(
      json['vulnerability'],
      'vulnerability',
    );
    return VulnerabilityIssueLinkResult(
      issue: VulnerabilityIssueSummary.fromJson(issueMap),
      vulnerability: ElderVulnerability.fromJson(vulnMap),
    );
  }

  /// Newly created remediation issue summary.
  final VulnerabilityIssueSummary issue;

  /// Updated vulnerability enriched with `remediationIssueId`.
  final ElderVulnerability vulnerability;
}

/// Aggregated SBOM vulnerability posture from `/api/v1/vulnerabilities/dashboard`.
@immutable
class VulnerabilityDashboard {
  /// Creates a [VulnerabilityDashboard] instance.
  const VulnerabilityDashboard({
    required this.vulnerabilitiesBySeverity,
    required this.componentVulnerabilitiesByStatus,
    required this.totalVulnerabilities,
    required this.affectedComponents,
  });

  /// Parses a [VulnerabilityDashboard] from an Elder dashboard JSON response.
  factory VulnerabilityDashboard.fromJson(Map<String, Object?> json) {
    return VulnerabilityDashboard(
      vulnerabilitiesBySeverity: JsonParsers.intCountMap(
        JsonParsers.lookup(
          json,
          'vulnerabilities_by_severity',
          altKey: 'vulnerabilitiesBySeverity',
        ),
        'vulnerabilities_by_severity',
      ),
      componentVulnerabilitiesByStatus: JsonParsers.intCountMap(
        JsonParsers.lookup(
          json,
          'component_vulnerabilities_by_status',
          altKey: 'componentVulnerabilitiesByStatus',
        ),
        'component_vulnerabilities_by_status',
      ),
      totalVulnerabilities: JsonParsers.requireInt(
        json,
        'total_vulnerabilities',
        altKey: 'totalVulnerabilities',
      ),
      affectedComponents: JsonParsers.requireInt(
        json,
        'affected_components',
        altKey: 'affectedComponents',
      ),
    );
  }

  /// Vulnerability counts keyed by severity.
  final Map<String, int> vulnerabilitiesBySeverity;

  /// Component-level vulnerability finding counts keyed by remediation status.
  final Map<String, int> componentVulnerabilitiesByStatus;

  /// Total distinct active vulnerabilities in the tenant.
  final int totalVulnerabilities;

  /// Count of distinct affected SBOM components.
  final int affectedComponents;
}

/// Runbook or knowledge document from `/api/v1/documents`.
@immutable
class ElderDocument {
  /// Creates an [ElderDocument] instance.
  const ElderDocument({
    required this.id,
    this.villageId,
    required this.title,
    required this.slug,
    this.category,
    required this.status,
    this.isPublic = false,
    this.visibility,
    this.tags = const <String>[],
    this.bodyHtml,
    this.bodyText,
    this.bodyMarkdown,
    this.publishedAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderDocument] from summary or detail document JSON.
  factory ElderDocument.fromJson(Map<String, Object?> json) {
    return ElderDocument(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      slug: JsonParsers.requireNonEmptyString(json, 'slug'),
      category: JsonParsers.optionalString(json, 'category'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      isPublic: JsonParsers.flexibleBool(
        json,
        'is_public',
        altKey: 'isPublic',
        defaultValue: false,
      ),
      visibility: JsonParsers.optionalString(
        json,
        'visibility',
      )?.trim().toLowerCase(),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      bodyHtml: JsonParsers.optionalString(
        json,
        'body_html',
        altKey: 'bodyHtml',
      ),
      bodyText: JsonParsers.optionalString(
        json,
        'body_text',
        altKey: 'bodyText',
      ),
      bodyMarkdown: JsonParsers.optionalString(
        json,
        'body_markdown',
        altKey: 'bodyMarkdown',
      ),
      publishedAt: JsonParsers.optionalDateTime(
        json,
        'published_at',
        altKey: 'publishedAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric document identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Document title.
  final String title;

  /// Globally unique URL slug.
  final String slug;

  /// Optional category classification.
  final String? category;

  /// Normalized publication status (`draft`, `published`, `archived`).
  final String status;

  /// Whether the document is publicly accessible.
  final bool isPublic;

  /// Normalized visibility rule (`public`, `authenticated`, `roles`, `users`).
  final String? visibility;

  /// Classification tags.
  final List<String> tags;

  /// Sanitized rendered HTML body (included on detail fetches).
  final String? bodyHtml;

  /// Plaintext extraction used for search indexing.
  final String? bodyText;

  /// Raw Markdown source (included on detail fetches).
  final String? bodyMarkdown;

  /// Publication timestamp.
  final DateTime? publishedAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Wiki or portal page from `/api/v1/pages`.
@immutable
class ElderPage {
  /// Creates an [ElderPage] instance.
  const ElderPage({
    required this.id,
    this.villageId,
    required this.title,
    required this.slug,
    required this.status,
    required this.visibility,
    this.isPublic = false,
    this.authorId,
    this.bodyHtml,
    this.publishedAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderPage] from `/api/v1/pages` list or detail JSON.
  factory ElderPage.fromJson(Map<String, Object?> json) {
    return ElderPage(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      slug: JsonParsers.requireNonEmptyString(json, 'slug'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      visibility: JsonParsers.requireLowerEnum(json, 'visibility'),
      isPublic: JsonParsers.flexibleBool(
        json,
        'is_public',
        altKey: 'isPublic',
        defaultValue: false,
      ),
      authorId: JsonParsers.optionalInt(json, 'author_id', altKey: 'authorId'),
      bodyHtml: JsonParsers.optionalString(
        json,
        'body_html',
        altKey: 'bodyHtml',
      ),
      publishedAt: JsonParsers.optionalDateTime(
        json,
        'published_at',
        altKey: 'publishedAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric page identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Page title.
  final String title;

  /// Tenant-scoped page slug.
  final String slug;

  /// Normalized publication status (`draft`, `published`, `archived`).
  final String status;

  /// Normalized visibility rule (`public`, `authenticated`, `roles`, `users`).
  final String visibility;

  /// Whether the page is publicly accessible.
  final bool isPublic;

  /// Identity ID of the author.
  final int? authorId;

  /// Sanitized HTML body (included on `GET /api/v1/pages/{slug}`).
  final String? bodyHtml;

  /// Publication timestamp.
  final DateTime? publishedAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Resolution record returned by `GET /api/v1/id/{village_id}`.
@immutable
class VillageIdResolution {
  /// Creates a [VillageIdResolution] instance.
  const VillageIdResolution({
    required this.villageId,
    required this.resourceType,
    required this.resourceId,
    this.title,
    required this.module,
    this.redirectUrl,
    this.shortLink,
  });

  /// Parses a [VillageIdResolution], accepting integer or string `resource_id`.
  factory VillageIdResolution.fromJson(Map<String, Object?> json) {
    return VillageIdResolution(
      villageId: JsonParsers.requireNonEmptyString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      resourceType: JsonParsers.requireLowerEnum(
        json,
        'resource_type',
        altKey: 'resourceType',
      ),
      resourceId: JsonParsers.requireIdString(
        JsonParsers.lookup(json, 'resource_id', altKey: 'resourceId'),
        'resource_id',
      ),
      title: JsonParsers.optionalString(json, 'title'),
      module: JsonParsers.requireLowerEnum(json, 'module'),
      redirectUrl: JsonParsers.optionalString(
        json,
        'redirect_url',
        altKey: 'redirectUrl',
      ),
      shortLink: JsonParsers.optionalString(
        json,
        'short_link',
        altKey: 'shortLink',
      ),
    );
  }

  /// Resolved `vlg-*` permalink identifier.
  final String villageId;

  /// Resolved lowercase resource type (`issue`, `entity`, `diagram`, etc.).
  final String resourceType;

  /// Resource identifier normalized to a [String] (integer ID or slug).
  final String resourceId;

  /// Optional display title of the resolved target.
  final String? title;

  /// Normalized Elder module owning this resource.
  final String module;

  /// WebUI redirect path resolved by Elder.
  final String? redirectUrl;

  /// Legacy short path (for example `/id/vlg-abc123`).
  final String? shortLink;
}

/// Autocomplete suggestion entry from `GET /api/v1/search/suggest`.
@immutable
class ElderSearchSuggestion {
  /// Creates an [ElderSearchSuggestion] instance.
  const ElderSearchSuggestion({
    required this.text,
    required this.type,
    required this.category,
  });

  /// Parses an [ElderSearchSuggestion] from a search suggestion JSON map.
  factory ElderSearchSuggestion.fromJson(Map<String, Object?> json) {
    return ElderSearchSuggestion(
      text: JsonParsers.requireNonEmptyString(json, 'text'),
      type: JsonParsers.requireLowerEnum(json, 'type'),
      category: JsonParsers.requireLowerEnum(json, 'category'),
    );
  }

  /// Suggested query or resource label text.
  final String text;

  /// Normalized resource family (`entity`, `organization`, `issue`).
  final String type;

  /// Matched field category (`name`, `title`).
  final String category;
}

/// Cross-resource universal search bundle from `GET /api/v1/search`.
@immutable
class ElderSearchResults {
  /// Creates an [ElderSearchResults] instance.
  const ElderSearchResults({
    required this.entities,
    required this.entitiesCount,
    required this.organizations,
    required this.organizationsCount,
    required this.issues,
    required this.issuesCount,
    required this.totalCount,
    required this.query,
    this.resourceTypes = const <String>[],
  });

  /// Parses an [ElderSearchResults] bundle from `/api/v1/search`.
  factory ElderSearchResults.fromJson(Map<String, Object?> json) {
    final entities = JsonParsers.objectList<ElderEntity>(
      json['entities'],
      'entities',
      ElderEntity.fromJson,
    );
    final organizations = JsonParsers.objectList<ElderOrganization>(
      json['organizations'],
      'organizations',
      ElderOrganization.fromJson,
    );
    final issues = JsonParsers.objectList<ElderIssue>(
      json['issues'],
      'issues',
      ElderIssue.fromJson,
    );

    final entitiesCount =
        JsonParsers.optionalInt(
          json,
          'entities_count',
          altKey: 'entitiesCount',
        ) ??
        entities.length;
    final organizationsCount =
        JsonParsers.optionalInt(
          json,
          'organizations_count',
          altKey: 'organizationsCount',
        ) ??
        organizations.length;
    final issuesCount =
        JsonParsers.optionalInt(json, 'issues_count', altKey: 'issuesCount') ??
        issues.length;
    final totalCount =
        JsonParsers.optionalInt(json, 'total_count', altKey: 'totalCount') ??
        (entitiesCount + organizationsCount + issuesCount);

    return ElderSearchResults(
      entities: entities,
      entitiesCount: entitiesCount,
      organizations: organizations,
      organizationsCount: organizationsCount,
      issues: issues,
      issuesCount: issuesCount,
      totalCount: totalCount,
      query: JsonParsers.optionalString(json, 'query') ?? '',
      resourceTypes: JsonParsers.stringList(
        JsonParsers.lookup(json, 'resource_types', altKey: 'resourceTypes'),
        'resource_types',
      ),
    );
  }

  /// Matching infrastructure entities.
  final List<ElderEntity> entities;

  /// Total matching entity count before pagination.
  final int entitiesCount;

  /// Matching organization units.
  final List<ElderOrganization> organizations;

  /// Total matching organization count before pagination.
  final int organizationsCount;

  /// Matching issues with normalized lowercase enums.
  final List<ElderIssue> issues;

  /// Total matching issue count before pagination.
  final int issuesCount;

  /// Combined total result count across included resource types.
  final int totalCount;

  /// Original search query string echoed by the backend.
  final String query;

  /// Resource families actually searched for the caller.
  final List<String> resourceTypes;
}

/// Architecture diagram summary from `GET /api/v1/diagrams`.
@immutable
class ElderDiagramSummary {
  /// Creates an [ElderDiagramSummary] instance.
  const ElderDiagramSummary({
    required this.id,
    this.villageId,
    required this.title,
    this.description,
    required this.status,
    this.isPublic = false,
    this.isTemplate = false,
    this.tags = const <String>[],
    this.thumbnailUrl,
    this.ownerIdentityId,
    this.preview,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderDiagramSummary] using [DiagramPreview.fromPreviewJson].
  factory ElderDiagramSummary.fromJson(Map<String, Object?> json) {
    final rawPreview = json['preview'];
    return ElderDiagramSummary(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      description: JsonParsers.optionalString(json, 'description'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      isPublic: JsonParsers.flexibleBool(
        json,
        'is_public',
        altKey: 'isPublic',
        defaultValue: false,
      ),
      isTemplate: JsonParsers.flexibleBool(
        json,
        'is_template',
        altKey: 'isTemplate',
        defaultValue: false,
      ),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      thumbnailUrl: JsonParsers.optionalString(
        json,
        'thumbnail_url',
        altKey: 'thumbnailUrl',
      ),
      ownerIdentityId: JsonParsers.optionalInt(
        json,
        'owner_identity_id',
        altKey: 'ownerIdentityId',
      ),
      preview: rawPreview == null
          ? null
          : DiagramPreview.fromPreviewJson(
              JsonParsers.requireMap(rawPreview, 'preview'),
            ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric diagram identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Diagram title.
  final String title;

  /// Optional diagram description.
  final String? description;

  /// Normalized lifecycle status (`draft`, `active`, `archived`).
  final String status;

  /// Whether the diagram is publicly visible.
  final bool isPublic;

  /// Whether this entry is a reusable template.
  final bool isTemplate;

  /// Classification tags.
  final List<String> tags;

  /// Optional pre-rendered thumbnail URL.
  final String? thumbnailUrl;

  /// Owner identity identifier.
  final int? ownerIdentityId;

  /// Lightweight preview geometry parsed via [DiagramPreview.fromPreviewJson].
  final DiagramPreview? preview;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Full diagram detail from `GET /api/v1/diagrams/{id}` with React Flow canvas.
@immutable
class ElderDiagramDetail {
  /// Creates an [ElderDiagramDetail] instance.
  const ElderDiagramDetail({
    required this.id,
    this.villageId,
    required this.title,
    this.description,
    required this.status,
    this.isPublic = false,
    this.isTemplate = false,
    this.tags = const <String>[],
    this.thumbnailUrl,
    this.ownerIdentityId,
    required this.content,
    required this.contentPreview,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderDiagramDetail], converting `content` with
  /// [DiagramPreview.fromReactFlowJson].
  factory ElderDiagramDetail.fromJson(Map<String, Object?> json) {
    final contentMap = JsonParsers.requireMap(json['content'], 'content');
    return ElderDiagramDetail(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      title: JsonParsers.requireNonEmptyString(json, 'title'),
      description: JsonParsers.optionalString(json, 'description'),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      isPublic: JsonParsers.flexibleBool(
        json,
        'is_public',
        altKey: 'isPublic',
        defaultValue: false,
      ),
      isTemplate: JsonParsers.flexibleBool(
        json,
        'is_template',
        altKey: 'isTemplate',
        defaultValue: false,
      ),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      thumbnailUrl: JsonParsers.optionalString(
        json,
        'thumbnail_url',
        altKey: 'thumbnailUrl',
      ),
      ownerIdentityId: JsonParsers.optionalInt(
        json,
        'owner_identity_id',
        altKey: 'ownerIdentityId',
      ),
      content: Map<String, Object?>.unmodifiable(contentMap),
      contentPreview: DiagramPreview.fromReactFlowJson(contentMap),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric diagram identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Diagram title.
  final String title;

  /// Optional diagram description.
  final String? description;

  /// Normalized lifecycle status (`draft`, `active`, `archived`).
  final String status;

  /// Whether the diagram is publicly visible.
  final bool isPublic;

  /// Whether this entry is a template.
  final bool isTemplate;

  /// Classification tags.
  final List<String> tags;

  /// Optional pre-rendered thumbnail URL.
  final String? thumbnailUrl;

  /// Owner identity identifier.
  final int? ownerIdentityId;

  /// Raw React Flow `{nodes, edges}` payload map.
  final Map<String, Object?> content;

  /// Visual canvas model decoded via [DiagramPreview.fromReactFlowJson].
  final DiagramPreview contentPreview;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// CI/CD release pipeline summary from `GET /api/v1/flows`.
@immutable
class ElderFlowSummary {
  /// Creates an [ElderFlowSummary] instance.
  const ElderFlowSummary({
    required this.id,
    required this.flowId,
    this.villageId,
    required this.name,
    this.description,
    this.repositoryUrl,
    this.repositoryProvider,
    this.repositoryName = '',
    this.defaultBranch = 'main',
    this.gitopsEnabled = false,
    required this.status,
    this.isEnabled = true,
    this.tags = const <String>[],
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderFlowSummary] from `/api/v1/flows`.
  factory ElderFlowSummary.fromJson(Map<String, Object?> json) {
    return ElderFlowSummary(
      id: JsonParsers.requireInt(json, 'id'),
      flowId: JsonParsers.requireNonEmptyString(
        json,
        'flow_id',
        altKey: 'flowId',
      ),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      description: JsonParsers.optionalString(json, 'description'),
      repositoryUrl: JsonParsers.optionalString(
        json,
        'repository_url',
        altKey: 'repositoryUrl',
      ),
      repositoryProvider: JsonParsers.optionalString(
        json,
        'repository_provider',
        altKey: 'repositoryProvider',
      ),
      repositoryName:
          JsonParsers.optionalString(
            json,
            'repository_name',
            altKey: 'repositoryName',
          ) ??
          '',
      defaultBranch:
          JsonParsers.optionalString(
            json,
            'default_branch',
            altKey: 'defaultBranch',
          ) ??
          'main',
      gitopsEnabled: JsonParsers.flexibleBool(
        json,
        'gitops_enabled',
        altKey: 'gitopsEnabled',
        defaultValue: false,
      ),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      isEnabled: JsonParsers.flexibleBool(
        json,
        'is_enabled',
        altKey: 'isEnabled',
        defaultValue: true,
      ),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric database pipeline ID.
  final int id;

  /// Stable pipeline UUID/string identifier.
  final String flowId;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Pipeline display name.
  final String name;

  /// Optional pipeline description.
  final String? description;

  /// Source repository URL.
  final String? repositoryUrl;

  /// Hosting provider (`github`, `gitlab`, etc.).
  final String? repositoryProvider;

  /// Repository `org/name` slug.
  final String repositoryName;

  /// Default source branch (`main`, `release/v1.0.X`, etc.).
  final String defaultBranch;

  /// Whether GitOps sync is enabled for this flow.
  final bool gitopsEnabled;

  /// Normalized lifecycle status (`draft`, `active`, etc.).
  final String status;

  /// Whether automated pipeline triggers are active.
  final bool isEnabled;

  /// Classification tags.
  final List<String> tags;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// CI/CD flow detail from `GET /api/v1/flows/{id}` with ordered [stages].
@immutable
class ElderFlowDetail {
  /// Creates an [ElderFlowDetail] instance.
  const ElderFlowDetail({
    required this.summary,
    required this.stages,
    required this.stageCount,
  });

  /// Parses an [ElderFlowDetail] with ordered [FlowStageNode] entries.
  factory ElderFlowDetail.fromJson(Map<String, Object?> json) {
    final summary = ElderFlowSummary.fromJson(json);
    final rawStages =
        JsonParsers.optionalList(json['stages'], 'stages') ?? const <Object?>[];
    final stages = FlowStageNode.listFromJson(rawStages);
    final stageCount =
        JsonParsers.optionalInt(json, 'stage_count', altKey: 'stageCount') ??
        stages.length;
    return ElderFlowDetail(
      summary: summary,
      stages: stages,
      stageCount: stageCount,
    );
  }

  /// Core pipeline metadata fields.
  final ElderFlowSummary summary;

  /// Ordered promotion stages rendered by the flow pipeline viewer.
  final List<FlowStageNode> stages;

  /// Total stage count reported by the API.
  final int stageCount;
}

/// Automation stream playbook summary from `GET /api/v1/streams`.
@immutable
class ElderStreamSummary {
  /// Creates an [ElderStreamSummary] instance.
  const ElderStreamSummary({
    required this.id,
    this.villageId,
    required this.name,
    this.description,
    this.ownerIdentityId,
    this.createdByIdentityId,
    this.triggerType,
    this.isPublic = false,
    this.isTemplate = false,
    this.isEnabled = true,
    required this.status,
    this.tags = const <String>[],
    this.executionCount = 0,
    this.successCount = 0,
    this.failureCount = 0,
    this.lastExecutionAt,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderStreamSummary] from `/api/v1/streams`.
  factory ElderStreamSummary.fromJson(Map<String, Object?> json) {
    return ElderStreamSummary(
      id: JsonParsers.requireInt(json, 'id'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      description: JsonParsers.optionalString(json, 'description'),
      ownerIdentityId: JsonParsers.optionalInt(
        json,
        'owner_identity_id',
        altKey: 'ownerIdentityId',
      ),
      createdByIdentityId: JsonParsers.optionalInt(
        json,
        'created_by_identity_id',
        altKey: 'createdByIdentityId',
      ),
      triggerType: JsonParsers.optionalString(
        json,
        'trigger_type',
        altKey: 'triggerType',
      )?.trim().toLowerCase(),
      isPublic: JsonParsers.flexibleBool(
        json,
        'is_public',
        altKey: 'isPublic',
        defaultValue: false,
      ),
      isTemplate: JsonParsers.flexibleBool(
        json,
        'is_template',
        altKey: 'isTemplate',
        defaultValue: false,
      ),
      isEnabled: JsonParsers.flexibleBool(
        json,
        'is_enabled',
        altKey: 'isEnabled',
        defaultValue: true,
      ),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      executionCount:
          JsonParsers.optionalInt(
            json,
            'execution_count',
            altKey: 'executionCount',
          ) ??
          0,
      successCount:
          JsonParsers.optionalInt(
            json,
            'success_count',
            altKey: 'successCount',
          ) ??
          0,
      failureCount:
          JsonParsers.optionalInt(
            json,
            'failure_count',
            altKey: 'failureCount',
          ) ??
          0,
      lastExecutionAt: JsonParsers.optionalDateTime(
        json,
        'last_execution_at',
        altKey: 'lastExecutionAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric playbook identifier.
  final int id;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Playbook display name.
  final String name;

  /// Optional playbook description.
  final String? description;

  /// Owning identity identifier.
  final int? ownerIdentityId;

  /// Creator identity identifier.
  final int? createdByIdentityId;

  /// Normalized trigger mechanism (`manual`, `webhook`, `cron`, etc.).
  final String? triggerType;

  /// Whether the stream playbook is publicly readable.
  final bool isPublic;

  /// Whether the playbook is a template.
  final bool isTemplate;

  /// Whether triggers are currently enabled.
  final bool isEnabled;

  /// Normalized lifecycle status (`draft`, `active`, `archived`).
  final String status;

  /// Classification tags.
  final List<String> tags;

  /// Cumulative execution count.
  final int executionCount;

  /// Cumulative successful execution count.
  final int successCount;

  /// Cumulative failed execution count.
  final int failureCount;

  /// Timestamp of most recent execution.
  final DateTime? lastExecutionAt;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Active collaborative editor lock metadata attached to an [ElderStreamDetail].
@immutable
class StreamEditorLock {
  /// Creates a [StreamEditorLock] instance.
  const StreamEditorLock({
    required this.playbookId,
    this.lockedByIdentityId,
    this.lockedByName,
    this.lockedAt,
    this.expiresAt,
    this.isHolder = false,
  });

  /// Parses a [StreamEditorLock] from `editor_lock` JSON.
  factory StreamEditorLock.fromJson(Map<String, Object?> json) {
    return StreamEditorLock(
      playbookId: JsonParsers.requireInt(
        json,
        'playbook_id',
        altKey: 'playbookId',
      ),
      lockedByIdentityId: JsonParsers.optionalInt(
        json,
        'locked_by_identity_id',
        altKey: 'lockedByIdentityId',
      ),
      lockedByName: JsonParsers.optionalString(
        json,
        'locked_by_name',
        altKey: 'lockedByName',
      ),
      lockedAt: JsonParsers.optionalDateTime(
        json,
        'locked_at',
        altKey: 'lockedAt',
      ),
      expiresAt: JsonParsers.optionalDateTime(
        json,
        'expires_at',
        altKey: 'expiresAt',
      ),
      isHolder: JsonParsers.flexibleBool(
        json,
        'is_holder',
        altKey: 'isHolder',
        defaultValue: false,
      ),
    );
  }

  /// Playbook identifier holding the lock.
  final int playbookId;

  /// Identity ID of the lock holder.
  final int? lockedByIdentityId;

  /// Display name of the lock holder.
  final String? lockedByName;

  /// Timestamp when the lock was acquired.
  final DateTime? lockedAt;

  /// Timestamp when the lock lease expires.
  final DateTime? expiresAt;

  /// Whether the authenticated caller holds this lock.
  final bool isHolder;
}

/// Full stream detail from `GET /api/v1/streams/{id}` with canvas & lock info.
@immutable
class ElderStreamDetail {
  /// Creates an [ElderStreamDetail] instance.
  const ElderStreamDetail({
    required this.summary,
    this.version,
    this.canvasData,
    this.canvasPreview,
    this.editorLock,
  });

  /// Parses an [ElderStreamDetail], decoding `canvas_data` with
  /// [DiagramPreview.fromReactFlowJson] and `editor_lock` when present.
  factory ElderStreamDetail.fromJson(Map<String, Object?> json) {
    final rawCanvas = JsonParsers.optionalMap(
      JsonParsers.lookup(json, 'canvas_data', altKey: 'canvasData'),
      'canvas_data',
    );
    final rawLock = JsonParsers.optionalMap(
      JsonParsers.lookup(json, 'editor_lock', altKey: 'editorLock'),
      'editor_lock',
    );
    return ElderStreamDetail(
      summary: ElderStreamSummary.fromJson(json),
      version: JsonParsers.optionalInt(json, 'version'),
      canvasData: rawCanvas,
      canvasPreview: rawCanvas == null
          ? null
          : DiagramPreview.fromReactFlowJson(
              Map<String, dynamic>.from(rawCanvas),
            ),
      editorLock: rawLock == null ? null : StreamEditorLock.fromJson(rawLock),
    );
  }

  /// Core playbook summary fields.
  final ElderStreamSummary summary;

  /// Current playbook version number when published/saved.
  final int? version;

  /// Raw React Flow `canvas_data` payload if present.
  final Map<String, Object?>? canvasData;

  /// Visual preview parsed via [DiagramPreview.fromReactFlowJson] when present.
  final DiagramPreview? canvasPreview;

  /// Active editor lock if another or current user holds the canvas lock.
  final StreamEditorLock? editorLock;
}

/// Stream execution history item from `GET /api/v1/streams/executions`.
@immutable
class StreamExecutionItem {
  /// Creates a [StreamExecutionItem] instance.
  const StreamExecutionItem({
    required this.id,
    required this.executionId,
    required this.playbookId,
    this.streamId,
    this.streamName,
    required this.status,
    required this.triggerType,
    this.inputData,
    this.outputData,
    this.errorMessage,
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.durationMs,
  });

  /// Parses a [StreamExecutionItem] from `/api/v1/streams/executions`.
  factory StreamExecutionItem.fromJson(Map<String, Object?> json) {
    return StreamExecutionItem(
      id: JsonParsers.requireInt(json, 'id'),
      executionId: JsonParsers.requireNonEmptyString(
        json,
        'execution_id',
        altKey: 'executionId',
      ),
      playbookId: JsonParsers.requireInt(
        json,
        'playbook_id',
        altKey: 'playbookId',
      ),
      streamId: JsonParsers.optionalInt(json, 'stream_id', altKey: 'streamId'),
      streamName: JsonParsers.optionalString(
        json,
        'stream_name',
        altKey: 'streamName',
      ),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      triggerType: JsonParsers.requireLowerEnum(
        json,
        'trigger_type',
        altKey: 'triggerType',
      ),
      inputData: JsonParsers.optionalMap(
        JsonParsers.lookup(json, 'input_data', altKey: 'inputData'),
        'input_data',
      ),
      outputData: JsonParsers.optionalMap(
        JsonParsers.lookup(json, 'output_data', altKey: 'outputData'),
        'output_data',
      ),
      errorMessage: JsonParsers.optionalString(
        json,
        'error_message',
        altKey: 'errorMessage',
      ),
      startedAt: JsonParsers.optionalDateTime(
        json,
        'started_at',
        altKey: 'startedAt',
      ),
      completedAt: JsonParsers.optionalDateTime(
        json,
        'completed_at',
        altKey: 'completedAt',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      durationMs: JsonParsers.optionalInt(
        json,
        'duration_ms',
        altKey: 'durationMs',
      ),
    );
  }

  /// Numeric database execution row identifier.
  final int id;

  /// Execution UUID identifier.
  final String executionId;

  /// Playbook numeric identifier.
  final int playbookId;

  /// Optional tenant-wide stream identifier mirror.
  final int? streamId;

  /// Optional playbook name included in tenant-wide execution lists.
  final String? streamName;

  /// Normalized execution state (`running`, `paused`, `completed`, `failed`).
  final String status;

  /// Normalized trigger source (`manual`, `webhook`, `cron`, etc.).
  final String triggerType;

  /// Optional execution input JSON payload.
  final Map<String, Object?>? inputData;

  /// Optional execution output JSON payload.
  final Map<String, Object?>? outputData;

  /// Failure summary when status is `failed`.
  final String? errorMessage;

  /// Execution start timestamp.
  final DateTime? startedAt;

  /// Execution completion timestamp.
  final DateTime? completedAt;

  /// Execution creation timestamp.
  final DateTime? createdAt;

  /// Total execution duration in milliseconds.
  final int? durationMs;
}

/// CodeRun execution record returned by `/api/v1/runs/executions` and detail views.
@immutable
class ElderRunExecution {
  /// Creates an [ElderRunExecution] instance.
  const ElderRunExecution({
    required this.id,
    required this.executionId,
    required this.functionId,
    this.functionName,
    this.runtime,
    required this.status,
    required this.triggerType,
    this.triggeredByIdentityId,
    this.workerId,
    this.inputData,
    this.outputData,
    this.stdoutLog,
    this.stderrLog,
    this.exitCode,
    this.errorMessage,
    this.startedAt,
    this.completedAt,
    this.durationMs,
    this.createdAt,
  });

  /// Parses an [ElderRunExecution] from a CodeRun execution JSON object.
  factory ElderRunExecution.fromJson(Map<String, Object?> json) {
    return ElderRunExecution(
      id: JsonParsers.requireInt(json, 'id'),
      executionId: JsonParsers.requireNonEmptyString(
        json,
        'execution_id',
        altKey: 'executionId',
      ),
      functionId: JsonParsers.requireInt(
        json,
        'function_id',
        altKey: 'functionId',
      ),
      functionName: JsonParsers.optionalString(
        json,
        'function_name',
        altKey: 'functionName',
      ),
      runtime: JsonParsers.optionalString(
        json,
        'runtime',
      )?.trim().toLowerCase(),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      triggerType: JsonParsers.requireLowerEnum(
        json,
        'trigger_type',
        altKey: 'triggerType',
      ),
      triggeredByIdentityId: JsonParsers.optionalInt(
        json,
        'triggered_by_identity_id',
        altKey: 'triggeredByIdentityId',
      ),
      workerId: JsonParsers.optionalString(
        json,
        'worker_id',
        altKey: 'workerId',
      ),
      inputData: JsonParsers.lookup(json, 'input_data', altKey: 'inputData'),
      outputData: JsonParsers.lookup(json, 'output_data', altKey: 'outputData'),
      stdoutLog: JsonParsers.optionalString(
        json,
        'stdout_log',
        altKey: 'stdoutLog',
      ),
      stderrLog: JsonParsers.optionalString(
        json,
        'stderr_log',
        altKey: 'stderrLog',
      ),
      exitCode: JsonParsers.optionalInt(json, 'exit_code', altKey: 'exitCode'),
      errorMessage: JsonParsers.optionalString(
        json,
        'error_message',
        altKey: 'errorMessage',
      ),
      startedAt: JsonParsers.optionalDateTime(
        json,
        'started_at',
        altKey: 'startedAt',
      ),
      completedAt: JsonParsers.optionalDateTime(
        json,
        'completed_at',
        altKey: 'completedAt',
      ),
      durationMs: JsonParsers.optionalInt(
        json,
        'duration_ms',
        altKey: 'durationMs',
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
    );
  }

  /// Numeric database execution row identifier.
  final int id;

  /// Execution UUID identifier.
  final String executionId;

  /// Target function numeric identifier.
  final int functionId;

  /// Parent function display name when enriched.
  final String? functionName;

  /// Normalized runtime name (`python`, `node`, `bash`, etc.) when enriched.
  final String? runtime;

  /// Normalized execution status (`queued`, `running`, `succeeded`, `failed`).
  final String status;

  /// Normalized trigger mode (`manual`, `cron`, `webhook`, etc.).
  final String triggerType;

  /// Identity ID that triggered the run when available.
  final int? triggeredByIdentityId;

  /// Assigned sandbox worker identifier.
  final String? workerId;

  /// Raw JSON input payload passed to the invocation.
  final Object? inputData;

  /// Raw JSON output emitted by the function.
  final Object? outputData;

  /// Captured standard output log tail.
  final String? stdoutLog;

  /// Captured standard error log tail.
  final String? stderrLog;

  /// Process exit code upon completion.
  final int? exitCode;

  /// Structured error message if execution failed.
  final String? errorMessage;

  /// Execution start timestamp.
  final DateTime? startedAt;

  /// Execution completion timestamp.
  final DateTime? completedAt;

  /// Execution wall-clock duration in milliseconds.
  final int? durationMs;

  /// Queue/creation timestamp.
  final DateTime? createdAt;
}

/// Serverless CodeRun function definition from `/api/v1/runs`.
@immutable
class ElderRunFunction {
  /// Creates an [ElderRunFunction] instance.
  const ElderRunFunction({
    required this.id,
    this.tenantId,
    this.villageId,
    required this.name,
    this.description,
    required this.runtime,
    this.code,
    this.storageBackend = 'database',
    this.storageKey,
    this.codeSha256,
    this.entrypoint,
    this.timeoutSeconds = 30,
    this.memoryMb = 256,
    this.envVars = const <String, Object?>{},
    this.grantedScopes = const <String>[],
    this.allowedEgressDomains = const <String>[],
    this.scheduleCron,
    this.executionNamespace = 'default',
    this.workerCluster,
    this.isEnabled = true,
    this.latestVersion,
    this.recentExecutions = const <ElderRunExecution>[],
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderRunFunction] from `/api/v1/runs` or `/api/v1/runs/{id}`.
  factory ElderRunFunction.fromJson(Map<String, Object?> json) {
    return ElderRunFunction(
      id: JsonParsers.requireInt(json, 'id'),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      description: JsonParsers.optionalString(json, 'description'),
      runtime: JsonParsers.requireLowerEnum(json, 'runtime'),
      code: JsonParsers.optionalString(json, 'code'),
      storageBackend:
          JsonParsers.optionalString(
            json,
            'storage_backend',
            altKey: 'storageBackend',
          ) ??
          'database',
      storageKey: JsonParsers.optionalString(
        json,
        'storage_key',
        altKey: 'storageKey',
      ),
      codeSha256: JsonParsers.optionalString(
        json,
        'code_sha256',
        altKey: 'codeSha256',
      ),
      entrypoint: JsonParsers.optionalString(json, 'entrypoint'),
      timeoutSeconds:
          JsonParsers.optionalInt(
            json,
            'timeout_seconds',
            altKey: 'timeoutSeconds',
          ) ??
          30,
      memoryMb:
          JsonParsers.optionalInt(json, 'memory_mb', altKey: 'memoryMb') ?? 256,
      envVars:
          JsonParsers.optionalMap(
            JsonParsers.lookup(json, 'env_vars', altKey: 'envVars'),
            'env_vars',
          ) ??
          const <String, Object?>{},
      grantedScopes: JsonParsers.stringList(
        JsonParsers.lookup(json, 'granted_scopes', altKey: 'grantedScopes'),
        'granted_scopes',
      ),
      allowedEgressDomains: JsonParsers.stringList(
        JsonParsers.lookup(
          json,
          'allowed_egress_domains',
          altKey: 'allowedEgressDomains',
        ),
        'allowed_egress_domains',
      ),
      scheduleCron: JsonParsers.optionalString(
        json,
        'schedule_cron',
        altKey: 'scheduleCron',
      ),
      executionNamespace:
          JsonParsers.optionalString(
            json,
            'execution_namespace',
            altKey: 'executionNamespace',
          ) ??
          'default',
      workerCluster: JsonParsers.optionalString(
        json,
        'worker_cluster',
        altKey: 'workerCluster',
      ),
      isEnabled: JsonParsers.flexibleBool(
        json,
        'is_enabled',
        altKey: 'isEnabled',
        defaultValue: true,
      ),
      latestVersion: JsonParsers.optionalInt(
        json,
        'latest_version',
        altKey: 'latestVersion',
      ),
      recentExecutions: JsonParsers.objectList<ElderRunExecution>(
        JsonParsers.lookup(
          json,
          'recent_executions',
          altKey: 'recentExecutions',
        ),
        'recent_executions',
        ElderRunExecution.fromJson,
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric function identifier.
  final int id;

  /// Owning tenant identifier.
  final int? tenantId;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Function name.
  final String name;

  /// Optional function description.
  final String? description;

  /// Normalized runtime (`python`, `node`, `bash`, etc.).
  final String runtime;

  /// Inline source code when stored in database or returned with detail.
  final String? code;

  /// Code artifact storage backend (`database`, `s3`, etc.).
  final String storageBackend;

  /// Object storage key when externalized.
  final String? storageKey;

  /// SHA-256 digest of the source bundle.
  final String? codeSha256;

  /// Handler entrypoint symbol if defined.
  final String? entrypoint;

  /// Execution timeout budget in seconds.
  final int timeoutSeconds;

  /// Memory limit in MiB.
  final int memoryMb;

  /// Configured environment variables (non-secret keys/metadata).
  final Map<String, Object?> envVars;

  /// OIDC scopes granted to the function token.
  final List<String> grantedScopes;

  /// Egress domain allowlist configured for sandbox network policy.
  final List<String> allowedEgressDomains;

  /// Optional cron schedule string.
  final String? scheduleCron;

  /// Target Kubernetes execution namespace.
  final String executionNamespace;

  /// Optional pinned worker cluster identifier.
  final String? workerCluster;

  /// Whether manual or scheduled invocations are permitted.
  final bool isEnabled;

  /// Latest code revision number (present on detail response).
  final int? latestVersion;

  /// Recent invocation history entries (present on detail response).
  final List<ElderRunExecution> recentExecutions;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}

/// Governed AI resource catalog entry returned by `/api/v1/ai/resources`.
@immutable
class ElderAiResource {
  /// Creates an [ElderAiResource] instance.
  const ElderAiResource({
    required this.id,
    this.tenantId,
    this.villageId,
    this.organizationId,
    required this.name,
    this.description,
    required this.resourceType,
    this.provider,
    this.modelName,
    this.endpointUrl,
    required this.status,
    this.agreementLevel,
    this.planInfo,
    this.budgetMonthly,
    this.costPer10mTokens,
    this.seats,
    this.parentSystemId,
    this.ownerId,
    this.notes,
    this.tags = const <String>[],
    this.metadata,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  /// Parses an [ElderAiResource] from `/api/v1/ai/resources`.
  factory ElderAiResource.fromJson(Map<String, Object?> json) {
    return ElderAiResource(
      id: JsonParsers.requireInt(json, 'id'),
      tenantId: JsonParsers.optionalInt(json, 'tenant_id', altKey: 'tenantId'),
      villageId: JsonParsers.optionalString(
        json,
        'village_id',
        altKey: 'villageId',
      ),
      organizationId: JsonParsers.optionalInt(
        json,
        'organization_id',
        altKey: 'organizationId',
      ),
      name: JsonParsers.requireNonEmptyString(json, 'name'),
      description: JsonParsers.optionalString(json, 'description'),
      resourceType: JsonParsers.requireLowerEnum(
        json,
        'resource_type',
        altKey: 'resourceType',
      ),
      provider: JsonParsers.optionalString(json, 'provider'),
      modelName: JsonParsers.optionalString(
        json,
        'model_name',
        altKey: 'modelName',
      ),
      endpointUrl: JsonParsers.optionalString(
        json,
        'endpoint_url',
        altKey: 'endpointUrl',
      ),
      status: JsonParsers.requireLowerEnum(json, 'status'),
      agreementLevel: JsonParsers.optionalString(
        json,
        'agreement_level',
        altKey: 'agreementLevel',
      )?.trim().toLowerCase(),
      planInfo: JsonParsers.optionalString(
        json,
        'plan_info',
        altKey: 'planInfo',
      ),
      budgetMonthly: JsonParsers.optionalDouble(
        json,
        'budget_monthly',
        altKey: 'budgetMonthly',
      ),
      costPer10mTokens: JsonParsers.optionalDouble(
        json,
        'cost_per_10m_tokens',
        altKey: 'costPer10mTokens',
      ),
      seats: JsonParsers.optionalInt(json, 'seats'),
      parentSystemId: JsonParsers.optionalInt(
        json,
        'parent_system_id',
        altKey: 'parentSystemId',
      ),
      ownerId: JsonParsers.optionalInt(json, 'owner_id', altKey: 'ownerId'),
      notes: JsonParsers.optionalString(json, 'notes'),
      tags: JsonParsers.stringList(json['tags'], 'tags'),
      metadata: JsonParsers.optionalMap(json['metadata'], 'metadata'),
      isActive: JsonParsers.flexibleBool(
        json,
        'is_active',
        altKey: 'isActive',
        defaultValue: true,
      ),
      createdAt: JsonParsers.optionalDateTime(
        json,
        'created_at',
        altKey: 'createdAt',
      ),
      updatedAt: JsonParsers.optionalDateTime(
        json,
        'updated_at',
        altKey: 'updatedAt',
      ),
    );
  }

  /// Numeric AI resource identifier.
  final int id;

  /// Owning tenant identifier.
  final int? tenantId;

  /// Short `vlg-*` permalink identifier when minted.
  final String? villageId;

  /// Owning organization identifier.
  final int? organizationId;

  /// Catalog display name.
  final String name;

  /// Optional resource description.
  final String? description;

  /// Normalized resource kind (`llm`, `ai_gateway`, `mcp_server`, etc.).
  final String resourceType;

  /// Model or server vendor/provider name.
  final String? provider;

  /// Underlying LLM model identifier when applicable.
  final String? modelName;

  /// Configured gateway or MCP server endpoint URL.
  final String? endpointUrl;

  /// Normalized governance status (`pending_review`, `allowed`, `restricted`, `not_allowed`).
  final String status;

  /// Normalized license/privacy agreement tier (`user`, `team`, `enterprise`).
  final String? agreementLevel;

  /// Subscription plan details.
  final String? planInfo;

  /// Configured monthly budget ceiling in USD.
  final double? budgetMonthly;

  /// Configured unit price per 10M tokens in USD.
  final double? costPer10mTokens;

  /// Provisioned seat count when applicable.
  final int? seats;

  /// Linked parent system entity ID.
  final int? parentSystemId;

  /// Owning identity ID.
  final int? ownerId;

  /// Governance review notes.
  final String? notes;

  /// Classification tags.
  final List<String> tags;

  /// Optional metadata map.
  final Map<String, Object?>? metadata;

  /// Whether this AI resource record is active.
  final bool isActive;

  /// Creation timestamp.
  final DateTime? createdAt;

  /// Last update timestamp.
  final DateTime? updatedAt;
}
