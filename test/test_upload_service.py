from io import BytesIO
from unittest.mock import MagicMock
import pytest
from load_files.exceptions import FileTypeNotAllowedException, ValidationException
from load_files.models.upload_result import UploadResult


class TestUploadService:
    def test_upload_success(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
        sample_file_stream: BytesIO,
        sample_file_name: str,
    ):
        data_len = len(sample_file_stream.getvalue())
        mock_sftp_client.upload_file_stream.return_value = data_len

        result = service.upload_file(
            sample_file_name, sample_file_stream,
            "REPOSITORIO", "2026-05-17",
        )
        assert isinstance(result, UploadResult)
        assert result.success is True
        assert result.file_name == sample_file_name
        assert result.extension == ".xlsx"
        assert result.size_bytes == data_len
        assert result.size_display is not None
        assert "/REPOSITORIO/20260517/" in result.upload_path
        assert result.tipo_archivo == "REPOSITORIO"
        assert result.fecha == "2026-05-17"
        assert result.upload_time_seconds >= 0
        assert result.error is None
        mock_sftp_client.connect.assert_called_once()
        mock_sftp_client.ensure_directory.assert_called_once()
        mock_sftp_client.upload_file_stream.assert_called_once()
        mock_sftp_client.disconnect.assert_called_once()

    def test_upload_file_type_not_allowed(
        self,
        service: MagicMock,
        sample_file_stream: BytesIO,
        sample_file_name: str,
    ):
        with pytest.raises(FileTypeNotAllowedException) as exc:
            service.upload_file(sample_file_name, sample_file_stream, "INVALIDO", "2026-05-17")
        assert "INVALIDO" in str(exc.value.message)

    def test_upload_invalid_date_format(
        self,
        service: MagicMock,
        sample_file_stream: BytesIO,
        sample_file_name: str,
    ):
        with pytest.raises(ValidationException) as exc:
            service.upload_file(sample_file_name, sample_file_stream, "REPOSITORIO", "17-05-2026")
        assert "date format" in str(exc.value.message).lower()

    def test_upload_sftp_failure_returns_error_result(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
        valid_pdf_stream: BytesIO,
    ):
        mock_sftp_client.upload_file_stream.side_effect = Exception("Connection refused")
        result = service.upload_file("doc.pdf", valid_pdf_stream, "REPOSITORIO", "2026-05-17")
        assert isinstance(result, UploadResult)
        assert result.success is False
        assert result.error is not None

    def test_upload_empty_csv_file(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
    ):
        mock_sftp_client.upload_file_stream.return_value = 0
        result = service.upload_file("empty.csv", BytesIO(b""), "REPOSITORIO", "2026-05-17")
        assert result.success is True
        assert result.size_bytes == 0
        assert result.size_display == "0.00 B"

    def test_upload_no_extension(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
        valid_csv_stream: BytesIO,
    ):
        mock_sftp_client.upload_file_stream.return_value = len(valid_csv_stream.getvalue())
        with pytest.raises(ValidationException) as exc:
            service.upload_file("archivo_sin_extension", valid_csv_stream, "REPOSITORIO", "2026-05-17")
        assert "Extension" in str(exc.value.message)

    def test_upload_lowercases_file_type(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
        sample_file_stream: BytesIO,
        sample_file_name: str,
    ):
        data_len = len(sample_file_stream.getvalue())
        mock_sftp_client.upload_file_stream.return_value = data_len
        result = service.upload_file(sample_file_name, sample_file_stream, "repositorio", "2026-05-17")
        assert result.success is True
        assert result.tipo_archivo == "REPOSITORIO"

    def test_upload_always_disconnects_on_error(
        self,
        service: MagicMock,
        mock_sftp_client: MagicMock,
        valid_pdf_stream: BytesIO,
    ):
        mock_sftp_client.upload_file_stream.side_effect = Exception("Error")
        service.upload_file("doc.pdf", valid_pdf_stream, "REPOSITORIO", "2026-05-17")
        mock_sftp_client.disconnect.assert_called_once()

    def test_upload_extension_not_allowed(
        self,
        service: MagicMock,
    ):
        with pytest.raises(ValidationException) as exc:
            service.validate_upload_request("malware.exe", "REPOSITORIO", "2026-05-17")
        assert ".exe" in str(exc.value.message)

    def test_magic_bytes_xlsx_ok(
        self,
        service: MagicMock,
        valid_xlsx_stream: BytesIO,
    ):
        result = service.validate_upload_request("datos.xlsx", "REPOSITORIO", "2026-05-17", valid_xlsx_stream)
        assert result == ("REPOSITORIO", ".xlsx", "2026-05-17")

    def test_magic_bytes_pdf_ok(
        self,
        service: MagicMock,
        valid_pdf_stream: BytesIO,
    ):
        result = service.validate_upload_request("doc.pdf", "REPOSITORIO", "2026-05-17", valid_pdf_stream)
        assert result == ("REPOSITORIO", ".pdf", "2026-05-17")

    def test_magic_bytes_csv_ok(
        self,
        service: MagicMock,
        valid_csv_stream: BytesIO,
    ):
        result = service.validate_upload_request("datos.csv", "REPOSITORIO", "2026-05-17", valid_csv_stream)
        assert result == ("REPOSITORIO", ".csv", "2026-05-17")

    def test_magic_bytes_xls_ok(
        self,
        service: MagicMock,
        valid_xls_stream: BytesIO,
    ):
        result = service.validate_upload_request("old.xls", "REPOSITORIO", "2026-05-17", valid_xls_stream)
        assert result == ("REPOSITORIO", ".xls", "2026-05-17")

    def test_magic_bytes_pdf_fake_excel(
        self,
        service: MagicMock,
    ):
        fake = BytesIO(b"PK\x03\x04\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00")
        with pytest.raises(ValidationException) as exc:
            service.validate_upload_request("fake.pdf", "REPOSITORIO", "2026-05-17", fake)
        assert "content does not match" in str(exc.value.message).lower()

    def test_magic_bytes_exe_renamed_to_pdf(
        self,
        service: MagicMock,
    ):
        fake = BytesIO(b"MZ\x90\x00\x03\x00\x00\x00\x04\x00\x00\x00\xff\xff\x00\x00")
        with pytest.raises(ValidationException) as exc:
            service.validate_upload_request("malware.pdf", "REPOSITORIO", "2026-05-17", fake)
        assert "content does not match" in str(exc.value.message).lower()
