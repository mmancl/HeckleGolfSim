#version 450

// ============================================================================
// Phase 5.1 — Indirect Draw Command Clamper (1 thread per LOD)
// Ensures VkDrawIndexedIndirectCommand.instance_count never exceeds allocated
// MultiMesh storage buffer capacity after parallel atomicAdd overflow.
// ============================================================================

layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;

struct DrawIndexedIndirectCmd {
    uint index_count;
    uint instance_count;
    uint first_index;
    int vertex_offset;
    uint first_instance;
};

layout(set = 0, binding = 0, std430) buffer CmdBuf {
    DrawIndexedIndirectCmd cmd;
} out_cmd;

layout(push_constant, std430) uniform ClampPush {
    uint max_instances;
    uint _pad0;
    uint _pad1;
    uint _pad2;
} pc;

void main() {
    if (out_cmd.cmd.instance_count > pc.max_instances) {
        out_cmd.cmd.instance_count = pc.max_instances;
    }
}
