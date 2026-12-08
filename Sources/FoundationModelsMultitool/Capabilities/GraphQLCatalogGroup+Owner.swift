// The owner of the GraphQL catalog groups that this package gives (Extras
// `GraphQLCatalogGroup.owner`): the host and the doctor rows name the package
// that gives a group, and the group check gives a diagnostic for a group with
// no owner.

import FoundationModelsExtras

extension GraphQLCatalogGroup {
    /// The owner of each group of this package: the name of the Swift package.
    static let multitoolOwner = "FoundationModelsMultitool"
}
