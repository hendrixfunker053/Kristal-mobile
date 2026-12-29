package org.kristal.port;

import android.database.Cursor;
import android.database.MatrixCursor;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsContract.Root;
import android.provider.DocumentsProvider;
import android.webkit.MimeTypeMap;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/** Muestra la carpeta de Kristal en el menú lateral de Archivos. */
public class ModsProvider extends DocumentsProvider {
    private static final String[] ROOTS = {Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID,
            Root.COLUMN_TITLE, Root.COLUMN_SUMMARY, Root.COLUMN_FLAGS, Root.COLUMN_ICON};
    private static final String[] DOCS = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_FLAGS};

    @Override
    public boolean onCreate() {
        return true;
    }

    private File base() {
        File dir = new File(getContext().getExternalFilesDir(null), "save/kristal");
        new File(dir, "mods").mkdirs();
        return dir;
    }

    private File file(String id) throws FileNotFoundException {
        try {
            File base = base().getCanonicalFile();
            if (id.equals("root")) return base;
            File f = new File(base, id).getCanonicalFile();
            if (!f.getPath().startsWith(base.getPath() + "/")) throw new FileNotFoundException(id);
            return f;
        } catch (IOException e) {
            throw new FileNotFoundException(id);
        }
    }

    private String id(File f) throws FileNotFoundException {
        String base = file("root").getPath();
        String path = f.getAbsolutePath();
        return path.length() <= base.length() ? "root" : path.substring(base.length() + 1);
    }

    private static String checkName(String name) throws FileNotFoundException {
        if (name.contains("/") || name.equals("..") || name.equals(".")) {
            throw new FileNotFoundException(name);
        }
        return name;
    }

    private void row(MatrixCursor c, File f) throws FileNotFoundException {
        String mime = Document.MIME_TYPE_DIR;
        int flags = Document.FLAG_SUPPORTS_DELETE | Document.FLAG_SUPPORTS_RENAME;
        if (f.isDirectory()) {
            flags |= Document.FLAG_DIR_SUPPORTS_CREATE;
        } else {
            flags |= Document.FLAG_SUPPORTS_WRITE;
            String ext = f.getName().substring(f.getName().lastIndexOf('.') + 1).toLowerCase();
            mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
            if (mime == null) mime = "application/octet-stream";
        }
        String id = id(f);
        c.newRow().add(Document.COLUMN_DOCUMENT_ID, id)
                .add(Document.COLUMN_DISPLAY_NAME, id.equals("root") ? "Kristal" : f.getName())
                .add(Document.COLUMN_MIME_TYPE, mime)
                .add(Document.COLUMN_SIZE, f.length())
                .add(Document.COLUMN_LAST_MODIFIED, f.lastModified())
                .add(Document.COLUMN_FLAGS, flags);
    }

    @Override
    public Cursor queryRoots(String[] projection) {
        base();
        MatrixCursor c = new MatrixCursor(projection != null ? projection : ROOTS);
        c.newRow().add(Root.COLUMN_ROOT_ID, "kristal")
                .add(Root.COLUMN_DOCUMENT_ID, "root")
                .add(Root.COLUMN_TITLE, "Kristal Mobile")
                .add(Root.COLUMN_SUMMARY, "Mods")
                .add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE | Root.FLAG_SUPPORTS_IS_CHILD)
                .add(Root.COLUMN_ICON, getContext().getApplicationInfo().icon);
        return c;
    }

    @Override
    public Cursor queryDocument(String documentId, String[] projection) throws FileNotFoundException {
        MatrixCursor c = new MatrixCursor(projection != null ? projection : DOCS);
        row(c, file(documentId));
        return c;
    }

    @Override
    public Cursor queryChildDocuments(String parentId, String[] projection, String sortOrder)
            throws FileNotFoundException {
        MatrixCursor c = new MatrixCursor(projection != null ? projection : DOCS);
        File[] files = file(parentId).listFiles();
        if (files != null) {
            for (File f : files) row(c, f);
        }
        return c;
    }

    @Override
    public boolean isChildDocument(String parentId, String documentId) {
        try {
            String parent = file(parentId).getPath() + "/";
            return file(documentId).getPath().startsWith(parent);
        } catch (FileNotFoundException e) {
            return false;
        }
    }

    @Override
    public ParcelFileDescriptor openDocument(String documentId, String mode, CancellationSignal signal)
            throws FileNotFoundException {
        return ParcelFileDescriptor.open(file(documentId), ParcelFileDescriptor.parseMode(mode));
    }

    @Override
    public String createDocument(String parentId, String mimeType, String displayName)
            throws FileNotFoundException {
        File parent = file(parentId);
        String name = checkName(displayName);
        File f = new File(parent, name);
        int dot = name.lastIndexOf('.');
        for (int i = 1; f.exists(); i++) {
            String next = dot > 0 ? name.substring(0, dot) + " (" + i + ")" + name.substring(dot)
                    : name + " (" + i + ")";
            f = new File(parent, next);
        }
        try {
            boolean ok = Document.MIME_TYPE_DIR.equals(mimeType) ? f.mkdir() : f.createNewFile();
            if (!ok) throw new FileNotFoundException(name);
        } catch (IOException e) {
            throw new FileNotFoundException(name);
        }
        return id(f);
    }

    private static boolean delete(File f) {
        File[] files = f.listFiles();
        if (files != null) {
            for (File child : files) delete(child);
        }
        return f.delete();
    }

    @Override
    public void deleteDocument(String documentId) throws FileNotFoundException {
        if (documentId.equals("root") || !delete(file(documentId))) {
            throw new FileNotFoundException(documentId);
        }
    }

    @Override
    public String renameDocument(String documentId, String displayName) throws FileNotFoundException {
        File f = file(documentId);
        File target = new File(f.getParentFile(), checkName(displayName));
        if (documentId.equals("root") || target.exists() || !f.renameTo(target)) {
            throw new FileNotFoundException(displayName);
        }
        return id(target);
    }
}
