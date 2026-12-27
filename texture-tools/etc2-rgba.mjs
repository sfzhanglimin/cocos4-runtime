#!/usr/bin/env node
// Custom ETC2 RGBA compressor for cocos-cli on Linux.
// Usage: etc2-rgba.mjs <src> <dest> [quality]
// - Input must be PNG. JPG/WebP source images are not converted.
// - EtcTool always writes KTX, so the KTX payload is repacked into PKM.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const KTX_MAGIC = Buffer.from([0xAB, 0x4B, 0x54, 0x58, 0x20, 0x31, 0x31, 0xBB, 0x0D, 0x0A, 0x1A, 0x0A]);
const GL_ETC2_RGBA8 = 0x9278;
const PKM_ETC2_RGBA_NO_MIPMAPS = 3;
const ETC2_RGBA_BLOCK_BYTES = 16;

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const TOOL_PATH = path.join(SCRIPT_DIR, 'linux-x64', 'EtcTool');

function readU32(buffer, offset, littleEndian) {
    return littleEndian ? buffer.readUInt32LE(offset) : buffer.readUInt32BE(offset);
}

function padToBlock(value) {
    return Math.ceil(value / 4) * 4;
}

export function convertKtxToPkm(input) {
    const ktx = Buffer.isBuffer(input) ? input : Buffer.from(input);
    if (ktx.length < 64 || !ktx.subarray(0, 12).equals(KTX_MAGIC)) {
        throw new Error('ETC2 compressor output is not a KTX file');
    }

    const endianness = ktx.readUInt32LE(12);
    const littleEndian = endianness === 0x04030201;
    if (!littleEndian && endianness !== 0x01020304) {
        throw new Error(`Unsupported KTX endianness: 0x${endianness.toString(16)}`);
    }

    const format = readU32(ktx, 28, littleEndian);
    if (format !== GL_ETC2_RGBA8) {
        throw new Error(`Unsupported KTX internal format: 0x${format.toString(16)}`);
    }

    const width = readU32(ktx, 36, littleEndian);
    const height = readU32(ktx, 40, littleEndian);
    const faces = readU32(ktx, 52, littleEndian);
    const mipmapLevels = readU32(ktx, 56, littleEndian);
    const keyValueBytes = readU32(ktx, 60, littleEndian);
    if (!width || !height || faces !== 1 || mipmapLevels !== 1) {
        throw new Error(`Unsupported KTX layout: ${width}x${height}, faces=${faces}, mipmaps=${mipmapLevels}`);
    }

    const imageSizeOffset = 64 + keyValueBytes;
    if (imageSizeOffset + 4 > ktx.length) {
        throw new Error('KTX image size field is missing');
    }
    const imageSize = readU32(ktx, imageSizeOffset, littleEndian);
    const dataOffset = imageSizeOffset + 4;
    const expectedSize = padToBlock(width) / 4 * (padToBlock(height) / 4) * ETC2_RGBA_BLOCK_BYTES;
    if (imageSize !== expectedSize || dataOffset + imageSize > ktx.length) {
        throw new Error(`Unexpected ETC2 RGBA block data size: ${imageSize}, expected ${expectedSize}`);
    }

    const pkm = Buffer.alloc(16 + imageSize);
    pkm.write('PKM ', 0, 'ascii');
    pkm.write('10', 4, 'ascii');
    pkm.writeUInt16BE(PKM_ETC2_RGBA_NO_MIPMAPS, 6);
    pkm.writeUInt16BE(padToBlock(width), 8);
    pkm.writeUInt16BE(padToBlock(height), 10);
    pkm.writeUInt16BE(width, 12);
    pkm.writeUInt16BE(height, 14);
    ktx.copy(pkm, 16, dataOffset, dataOffset + imageSize);
    return pkm;
}

function effortForQuality(quality) {
    if (quality === 'slow') {
        return 100;
    }
    if (quality === 'fast') {
        return 50;
    }
    const numeric = Number(quality);
    if (Number.isFinite(numeric)) {
        return Math.max(0, Math.min(100, Math.round(numeric)));
    }
    return 50;
}

async function main() {
    const [src, dest, quality = 'fast'] = process.argv.slice(2);
    if (!src || !dest) {
        console.error('Usage: etc2-rgba.mjs <src> <dest> [quality]');
        process.exitCode = 1;
        return;
    }

    if (path.extname(src).toLowerCase() !== '.png') {
        throw new Error(`ETC2 input must be PNG; JPG/WebP must stay as-is: ${src}`);
    }

    const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'cocos-etc2-'));
    const ktxPath = path.join(tempDir, 'output.ktx');
    try {
        const jobs = Math.max(1, Math.min(4, os.cpus().length));
        const result = spawnSync(TOOL_PATH, [
            src,
            '-format', 'RGBA8',
            '-effort', String(effortForQuality(quality)),
            '-jobs', String(jobs),
            '-output', ktxPath,
        ], { encoding: 'utf8' });

        if (result.error) {
            throw result.error;
        }
        if (result.status !== 0) {
            throw new Error(`EtcTool failed with code ${result.status}\n${result.stdout || ''}${result.stderr || ''}`);
        }

        const pkm = convertKtxToPkm(fs.readFileSync(ktxPath));
        fs.mkdirSync(path.dirname(dest), { recursive: true });
        fs.writeFileSync(dest, pkm);
    } finally {
        fs.rmSync(tempDir, { recursive: true, force: true });
    }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
    main().catch((error) => {
        console.error(error.stack || error.message);
        process.exitCode = 1;
    });
}
