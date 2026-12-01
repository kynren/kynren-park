import forge from 'node-forge';
import { manifestOf, passJson, solidPng, zipStore, type AppleWalletConfig, type WalletTicket } from './wallet.logic.js';

/**
 * The signature Apple Wallet checks: a detached PKCS#7 signature of manifest.json, made with the park's Pass Type ID
 * certificate and carrying Apple's WWDR certificate.
 */
export function signManifest(cfg: AppleWalletConfig, manifest: Buffer): Buffer {
  const cert = forge.pki.certificateFromPem(cfg.certPem);
  const wwdr = forge.pki.certificateFromPem(cfg.wwdrPem);
  const key = cfg.keyPassphrase ? forge.pki.decryptRsaPrivateKey(cfg.keyPem, cfg.keyPassphrase) : forge.pki.privateKeyFromPem(cfg.keyPem);
  if (!key) throw new Error('The Apple pass key could not be read (check its passphrase).');
  const p7 = forge.pkcs7.createSignedData();
  p7.content = forge.util.createBuffer(manifest.toString('binary'));
  p7.addCertificate(cert);
  p7.addCertificate(wwdr);
  p7.addSigner({
    key,
    certificate: cert,
    digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      { type: forge.pki.oids.signingTime, value: new Date() as any },
    ],
  });
  p7.sign({ detached: true });
  return Buffer.from(forge.asn1.toDer(p7.toAsn1()).getBytes(), 'binary');
}

/** The .pkpass file for one ticket. */
export function buildPkpass(cfg: AppleWalletConfig, t: WalletTicket, orgName: string, park: { lat: number; lng: number }): Buffer {
  const navy: [number, number, number] = [27, 43, 75];
  const files: Record<string, Buffer> = {
    'pass.json': Buffer.from(JSON.stringify(passJson(cfg, t, orgName, park))),
    'icon.png': solidPng(29, navy),
    'icon@2x.png': solidPng(58, navy),
    'icon@3x.png': solidPng(87, navy),
  };
  const manifest = manifestOf(files);
  return zipStore({ ...files, 'manifest.json': manifest, signature: signManifest(cfg, manifest) });
}
