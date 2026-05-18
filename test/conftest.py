from io import BytesIO
from unittest.mock import MagicMock
import pytest
from load_files.implementations.upload_service_impl import UploadServiceImpl


@pytest.fixture
def mock_sftp_client() -> MagicMock:
    client = MagicMock()
    client.upload_file_stream.return_value = 0
    return client


@pytest.fixture
def service(mock_sftp_client: MagicMock) -> UploadServiceImpl:
    return UploadServiceImpl(mock_sftp_client)


@pytest.fixture
def sample_file_name() -> str:
    return "reporte_prueba.xlsx"


@pytest.fixture
def sample_file_stream() -> BytesIO:
    return BytesIO(b"PK\x03\x04\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00")


@pytest.fixture  # type: ignore[misc]
def valid_xlsx_stream() -> BytesIO:
    return BytesIO(b"PK\x03\x04\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00")


@pytest.fixture
def valid_pdf_stream() -> BytesIO:
    return BytesIO(b"%PDF-1.4\n1 0 obj\nendobj\n")


@pytest.fixture
def valid_csv_stream() -> BytesIO:
    return BytesIO(b"col1,col2\nval1,val2\n")


@pytest.fixture
def valid_xls_stream() -> BytesIO:
    return BytesIO(b"\xD0\xCF\x11\xE0\xA1\xB1\x1A\xE1\x00\x00\x00\x00")
