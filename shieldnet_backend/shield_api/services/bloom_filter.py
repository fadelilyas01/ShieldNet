import base64
from django.utils import timezone


class BloomFilterService:
    """
    Générateur de filtre de Bloom probabiliste pour vérification instantanée en mémoire côté client.
    Taille standard : 65536 bits (8192 octets = 8 Ko) avec 4 fonctions de hachage.
    """
    DEFAULT_SIZE_BITS = 65536
    DEFAULT_HASH_COUNT = 4

    @classmethod
    def generate_filter_payload(cls, size_bits=DEFAULT_SIZE_BITS, hash_count=DEFAULT_HASH_COUNT) -> dict:
        from shield_api.models import BlacklistedNumber
        
        active_hashes = list(
            BlacklistedNumber.objects.filter(is_blocked=True, is_whitelisted=False)
            .values_list('phone_hash', flat=True)
        )
        
        byte_size = (size_bits + 7) // 8
        bit_array = bytearray(byte_size)
        
        for phone_hash in active_hashes:
            try:
                h1 = int(phone_hash[:16], 16)
                h2 = int(phone_hash[16:32], 16) | 1
            except (ValueError, IndexError):
                continue
            
            for i in range(hash_count):
                bit_index = (h1 + i * h2) % size_bits
                byte_pos = bit_index // 8
                bit_pos = bit_index % 8
                bit_array[byte_pos] |= (1 << bit_pos)
                
        encoded_b64 = base64.b64encode(bit_array).decode('ascii')
        
        return {
            'format': 'bloom_filter_v1',
            'size_bits': size_bits,
            'size_bytes': byte_size,
            'hash_count': hash_count,
            'entries_count': len(active_hashes),
            'bit_array_base64': encoded_b64,
            'generated_at': timezone.now().isoformat(),
        }
