import CoreAuth
import Foundation

/// The company settings a person can edit, by their name on the wire.
public enum CompanyField: String, Sendable, CaseIterable, Hashable {
    case name, legalName, legalNameAr, industry, teamSize
    case email, emailFromName, emailReplyTo, phone
    case country, address, addressEn, addressAr, cityAr
    case taxId, regNo
    case currency, financialYearStart

    /// Whether the server lets the field be emptied.
    public var isClearable: Bool {
        ![.name, .currency, .financialYearStart].contains(self)
    }
}

public struct CompanySettings: Sendable, Equatable {
    /// An empty string means not set.
    public let values: [CompanyField: String]
    public let canManage: Bool
    public let stamp: String

    public subscript(field: CompanyField) -> String {
        values[field] ?? ""
    }
}

/// Only the fields the person changed, against the version they were looking at. Empty clears.
public struct CompanyChange: Sendable, Equatable {
    public let values: [CompanyField: String]
    public let stamp: String

    public init(values: [CompanyField: String], stamp: String) {
        self.values = values
        self.stamp = stamp
    }
}

public extension LiveAPI {
    func companySettings(_ scope: SessionScope) async -> Result<CompanySettings, APIProblem> {
        await read(scope) { client in
            let response = try await client.getCompanySettings().ok.body.json
            let data = response.data
            guard response.ok, let organization = UUID(uuidString: scope.organizationID),
                  try employeeUUID(data.id) == organization,
                  ["EGP", "USD", "SAR", "AED"].contains(data.currency)
            else { throw APIProblem(.unreachable) }
            _ = try employeeInstant(data.updatedAt)
            _ = try employeeInstant(data.createdAt)
            _ = try employeeText(data.name)
            _ = try employeeText(data.slug)
            _ = try employeeText(data.status)
            _ = try employeeText(data.financialYearStart)
            let values: [CompanyField: String?] = [
                .name: data.name, .legalName: data.legalName, .legalNameAr: data.legalNameAr,
                .industry: data.industry, .teamSize: data.teamSize, .email: data.email,
                .emailFromName: data.emailFromName, .emailReplyTo: data.emailReplyTo, .phone: data.phone,
                .country: data.country, .address: data.address, .addressEn: data.addressEn,
                .addressAr: data.addressAr, .cityAr: data.cityAr, .taxId: data.taxId, .regNo: data.regNo,
                .currency: data.currency, .financialYearStart: data.financialYearStart,
            ]
            return CompanySettings(
                values: values.compactMapValues(\.self), canManage: data.canManage, stamp: data.updatedAt
            )
        }
    }

    /// The receipt is the new version's stamp.
    func updateCompanySettings(
        _ scope: SessionScope, key: UUID, _ change: CompanyChange
    ) async -> Result<String, APIProblem> {
        await write(scope, key: key) { client, header in
            let emptied = change.values.filter { $0.value.isEmpty && $0.key.isClearable }.keys
            let values = change.values.filter { !emptied.contains($0.key) }
            return try await ExplicitNull.sending(Set(emptied.map(\.rawValue))) {
                let response = try await client.updateCompanySettings(
                    headers: .init(Idempotency_hyphen_Key: header),
                    body: .json(.init(
                        name: values[.name], legalName: values[.legalName], legalNameAr: values[.legalNameAr],
                        industry: values[.industry], country: values[.country], currency: values[.currency],
                        email: values[.email], emailFromName: values[.emailFromName],
                        emailReplyTo: values[.emailReplyTo], phone: values[.phone], address: values[.address],
                        addressEn: values[.addressEn], addressAr: values[.addressAr], cityAr: values[.cityAr],
                        taxId: values[.taxId], regNo: values[.regNo],
                        financialYearStart: values[.financialYearStart], teamSize: values[.teamSize],
                        expectedUpdatedAt: change.stamp
                    ))
                ).ok.body.json
                guard response.ok, let organization = UUID(uuidString: scope.organizationID),
                      try employeeUUID(response.data.id) == organization
                else { throw APIProblem(.unreachable) }
                _ = try employeeInstant(response.data.updatedAt)
                return response.data.updatedAt
            }
        }
    }
}
