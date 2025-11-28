import os
import requests
import zipfile
from pathlib import Path

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "raw").mkdir(exist_ok=True)

URL = "https://climate-conflict.org/www/latest-data/full"


def output_path():
    return data / "raw" / "ccvi-full-2025-3" / "index-full.parquet"


def download():
    """Download CCVI full index data from climate-conflict.org"""
    output_file = output_path()
    
    # Create parent directory if it doesn't exist
    output_file.parent.mkdir(parents=True, exist_ok=True)
    
    # Download to a temporary zip file first
    temp_zip = output_file.parent / "temp_download.zip"
    
    print(f"Downloading from {URL}...")
    
    try:
        response = requests.get(URL, stream=True)
        response.raise_for_status()
        
        # Get total file size if available
        total_size = int(response.headers.get('content-length', 0))
        
        # Download with progress indication
        print(f"Downloading ZIP file...")
        with open(temp_zip, 'wb') as f:
            if total_size == 0:
                f.write(response.content)
            else:
                downloaded = 0
                chunk_size = 8192
                for chunk in response.iter_content(chunk_size=chunk_size):
                    if chunk:
                        f.write(chunk)
                        downloaded += len(chunk)
                        progress = (downloaded / total_size) * 100
                        print(f"\rProgress: {progress:.1f}%", end='', flush=True)
                print()  # New line after progress
        
        print(f"Extracting parquet file...")
        # Extract the parquet file from the ZIP
        with zipfile.ZipFile(temp_zip, 'r') as zip_ref:

            # Extract the requested parquet file
            parquet_file = 'index-full.parquet'
            print(f"Extracting {parquet_file}...")
            
            # Extract to the target location
            with zip_ref.open(parquet_file) as source, open(output_file, 'wb') as target:
                target.write(source.read())
        
        # Clean up temporary zip file
        temp_zip.unlink()
        
        print(f"Download complete: {output_file}")
        
    except requests.exceptions.RequestException as e:
        print(f"Error downloading file: {e}")
        if temp_zip.exists():
            temp_zip.unlink()
        raise
    except Exception as e:
        print(f"Error processing file: {e}")
        if temp_zip.exists():
            temp_zip.unlink()
        raise


if __name__ == "__main__":
    download()
