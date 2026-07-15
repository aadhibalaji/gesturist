import Foundation

/// Static bone topology for the 21-joint Vision hand skeleton — which joints
/// are connected by a visible "bone." Shared by anything that draws a hand
/// pose (the live overlay, static template diagrams) so the topology is
/// defined exactly once.
public enum HandSkeleton {
    /// Each tuple is one bone, drawn as a line between the two joints.
    public static let bones: [(HandJointName, HandJointName)] = [
        (.wrist, .thumbCMC), (.thumbCMC, .thumbMP), (.thumbMP, .thumbIP), (.thumbIP, .thumbTip),
        (.wrist, .indexMCP), (.indexMCP, .indexPIP), (.indexPIP, .indexDIP), (.indexDIP, .indexTip),
        (.wrist, .middleMCP), (.middleMCP, .middlePIP), (.middlePIP, .middleDIP), (.middleDIP, .middleTip),
        (.wrist, .ringMCP), (.ringMCP, .ringPIP), (.ringPIP, .ringDIP), (.ringDIP, .ringTip),
        (.wrist, .littleMCP), (.littleMCP, .littlePIP), (.littlePIP, .littleDIP), (.littleDIP, .littleTip)
    ]
}
