#include "KeyPolicy.h"
// macOS file keychain: read only the CSP policy flags, never the key data.
int mirrorPolicy(SecKeyRef key) {
    const CSSM_KEY *info = NULL;
    if (SecKeyGetCSSMKey(key,&info) != errSecSuccess || info == NULL) return -1;
    unsigned flags = info->KeyHeader.KeyAttr;
    return ((flags & CSSM_KEYATTR_EXTRACTABLE) ? 1:0) |
           ((flags & CSSM_KEYATTR_SENSITIVE) ? 2:0) |
           ((flags & CSSM_KEYATTR_PERMANENT) ? 4:0);
}
#include <string.h>
OSStatus createBoundSigner(SecKeychainRef store, CFDataRef tag) {
    SecKeyRef pub=NULL,priv=NULL;
    const uint32_t base=CSSM_KEYATTR_PERMANENT|CSSM_KEYATTR_RETURN_REF;
    OSStatus rc=SecKeyCreatePair(store,CSSM_ALGID_RSA,2048,0,CSSM_KEYUSE_VERIFY,
      base|CSSM_KEYATTR_EXTRACTABLE,CSSM_KEYUSE_SIGN,
      base|CSSM_KEYATTR_SENSITIVE,NULL,&pub,&priv);
    if (rc) return rc;
    if (mirrorPolicy(priv)!=6) rc=errSecParam;
    char name[]="Mirror Journal | Docs signing only";
    SecKeychainAttribute attrs[2]={
        {kSecKeyPrintName,(UInt32)strlen(name),name},
        {kSecKeyApplicationTag,(UInt32)CFDataGetLength(tag),(void*)CFDataGetBytePtr(tag)}};
    SecKeychainAttributeList list={2,attrs};
    if(!rc)rc=SecKeychainItemModifyAttributesAndData((SecKeychainItemRef)priv,&list,0,NULL);
    if(!rc)rc=SecKeychainItemModifyAttributesAndData((SecKeychainItemRef)pub,&list,0,NULL);
    if(rc) {
        SecKeychainItemDelete((SecKeychainItemRef)priv);
        SecKeychainItemDelete((SecKeychainItemRef)pub);
    }
    CFRelease(priv);
    CFRelease(pub);
    return rc;
}
