// ETC2 Linux wrapper: KTX output from EtcTool must be repacked as PKM.
// Run: node --test texture-tools/test_etc2_pkm.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { convertKtxToPkm } from "./etc2-rgba.mjs";

const KTX_MAGIC = Buffer.from([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]);
const WRAPPER = fileURLToPath(new URL("./etc2-rgba.mjs", import.meta.url));

function makeKtx(width = 4, height = 4, format = 0x9278, mipmaps = 1) {
    const dataSize = Math.ceil(width / 4) * Math.ceil(height / 4) * 16;
    const ktx = Buffer.alloc(64 + 4 + dataSize);
    KTX_MAGIC.copy(ktx, 0);
    ktx.writeUInt32LE(0x04030201, 12);
    ktx.writeUInt32LE(format, 28);
    ktx.writeUInt32LE(width, 36);
    ktx.writeUInt32LE(height, 40);
    ktx.writeUInt32LE(1, 52);
    ktx.writeUInt32LE(mipmaps, 56);
    ktx.writeUInt32LE(0, 60);
    ktx.writeUInt32LE(dataSize, 64);
    for (let i = 0; i < dataSize; i++) {
        ktx[68 + i] = i % 256;
    }
    return ktx;
}

test("converts single-mipmap ETC2 RGBA KTX to a PKM header with the same payload", () => {
    const ktx = makeKtx();
    const pkm = convertKtxToPkm(ktx);
    assert.equal(pkm.length, 16 + 16);
    assert.equal(pkm.subarray(0, 6).toString("ascii"), "PKM 10");
    assert.equal(pkm.readUInt16BE(6), 3);
    assert.equal(pkm.readUInt16BE(8), 4);
    assert.equal(pkm.readUInt16BE(10), 4);
    assert.equal(pkm.readUInt16BE(12), 4);
    assert.equal(pkm.readUInt16BE(14), 4);
    assert.deepEqual(pkm.subarray(16), ktx.subarray(68));
});

test("pads encoded dimensions to the 4x4 block size", () => {
    const ktx = makeKtx(5, 9);
    const pkm = convertKtxToPkm(ktx);
    assert.equal(pkm.readUInt16BE(8), 8);
    assert.equal(pkm.readUInt16BE(10), 12);
    assert.equal(pkm.readUInt16BE(12), 5);
    assert.equal(pkm.readUInt16BE(14), 9);
});

test("rejects unknown KTX formats and mipmapped output", () => {
    assert.throws(() => convertKtxToPkm(makeKtx(4, 4, 0x9279)), /internal format/);
    assert.throws(() => convertKtxToPkm(makeKtx(4, 4, 0x9278, 2)), /mipmaps/);
});

test("ETC2 wrapper rejects JPG input instead of converting it", () => {
    const result = spawnSync(process.execPath, [WRAPPER, "/tmp/source.jpg", "/tmp/source.pkm"], {
        encoding: "utf8",
    });
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /ETC2 input must be PNG/);
});
