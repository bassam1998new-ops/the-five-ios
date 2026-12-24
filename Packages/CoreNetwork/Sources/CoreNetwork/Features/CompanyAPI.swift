import CoreAuth
import Foundation

/// The company settings a person can edit, by their name on the wire.
public enum CompanyField: String, Sendable, CaseIterable, Hashable {
    case name, legalName, legalNameAr, industry, teamSize
    case email, emailFromName, emailReplyTo, phone
    case country, address, addressEn, addressAr, cityAr
    case taxId, regNo
    case currency, financialYearStart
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

/// Only the fields the person changed, against the version they were looking at.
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
            let data = try await client.getCompanySettings().ok.body.json.data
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
            let values = change.values
            return try await client.updateCompanySettings(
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
            ).ok.body.json.data.updatedAt
        }
    }
}
